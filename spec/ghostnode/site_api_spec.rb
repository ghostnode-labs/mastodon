# frozen_string_literal: true

require 'rails_helper'

# GhostNode: signed website API - vectors shared with the website (stage R1b), client, receiver.
RSpec.describe Ghostnode::SiteApi, :ghostnode do
  let(:vectors) { JSON.parse(Rails.root.join('spec', 'fixtures', 'ghostnode', 'sozapi_vectors.json').read) }
  let(:secrets) { { vectors['kid'] => vectors['secret'], vectors['kid_prev'] => vectors['secret_prev'] } }

  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  describe 'test vectors of the website' do
    it 'derives the same keys (HKDF-SHA256, empty salt, two contexts)' do
      expect(described_class.key(vectors['secret'], described_class::CTX_TO_SITE).unpack1('H*')).to eq vectors['hkdf']['key_ghostsozials_to_site_hex']
      expect(described_class.key(vectors['secret'], described_class::CTX_TO_SOZ).unpack1('H*')).to eq vectors['hkdf']['key_site_to_ghostsozials_hex']
      expect(described_class.key(vectors['secret_prev'], described_class::CTX_TO_SITE).unpack1('H*')).to eq vectors['hkdf']['key_prev_ghostsozials_to_site_hex']
    end

    it 'signs the requests of GhostSocials exactly like the website expects (ok and ok_prev)' do
      cases = vectors['cases'].select { |c| c['kind'] == 'request' && %w(ok ok_prev).include?(c['expect']) }
      expect(cases.size).to be >= 4
      cases.each do |c|
        key = described_class.key(secrets.fetch(c['kid']), described_class::CTX_TO_SITE)
        expect(described_class.sign(c['raw'], key)).to eq(c['sig']), c['name']
      end
    end

    it 'answers the website request user.changed byte for byte like the vector and signs it with the GhostSocials key' do
      stub_open_site
      request = vectors['cases'].find { |c| c['expect'] == 'site_request' }
      answer = vectors['cases'].find { |c| c['name'] == 'GhostSocials response to user.changed' }
      code, body, kid, sig = described_class.receive(request['raw'], request['sig'], request['kid'], now: 1_800_000_001)
      expect([code, kid]).to eq [200, 'k1']
      expect(body).to eq answer['raw']
      expect(sig).to eq answer['sig']
    end

    it 'answers the website request account.alias byte for byte like the vector (website actor of the vector, linked and not linked)' do
      ClimateControl.modify(GHOSTSOZIALS_SITE_ACTOR_HOST: 'site.example') do
        request = vectors['cases'].find { |c| c['name'] == 'site request account.alias (verify with site-to-ghostsozials key)' }
        expect(described_class.sig_ok?(request['raw'], request['sig'], described_class.key(vectors['secret'], described_class::CTX_TO_SOZ))).to be true
        user = ghostnode_user(sub: '42')
        user.account.update!(username: 'natsuki')
        allow(ActivityPub::TagManager.instance).to receive(:uri_for).with(user.account).and_return('https://social.example/users/natsuki')
        allow(Rails.configuration.x).to receive(:local_domain).and_return('social.example')
        code, body, kid, sig = described_class.receive(request['raw'], request['sig'], request['kid'], now: 1_800_000_001)
        linked = vectors['cases'].find { |c| c['name'] == 'GhostSocials response to account.alias (linked)' }
        expect([code, kid, body, sig]).to eq [200, 'k1', linked['raw'], linked['sig']]
      end
    end

    it 'signs the vector answers of account.alias with the GhostSocials direction key (linked and not linked)' do
      answers = vectors['cases'].select { |c| c['kind'] == 'response' && c['request_act'] == 'account.alias' }
      expect(answers.size).to eq 2
      answers.each do |c|
        expect(described_class.sig_ok?(c['raw'], c['sig'], described_class.key(vectors['secret'], described_class::CTX_TO_SITE))).to be(true), c['name']
        expect(described_class.sig_ok?(c['raw'], c['sig'], described_class.key(vectors['secret'], described_class::CTX_TO_SOZ))).to be(false), c['name']
        expect(JSON.parse(c['raw'])).to include('t' => 'r', 'act' => 'account.alias', 'n' => c['request_n'], 'ok' => true)
      end
      expect(described_class::ACTS_IN).to include('account.alias')
      expect(described_class::ACTS_OUT).to_not include('account.alias')
    end

    it 'accepts the signed answer of the website and binds it to the request' do
      c = vectors['cases'].find { |x| x['expect'] == 'site_response' }
      json = described_class.verify_response(c['raw'], c['sig'], c['kid'], 'k1', vectors['secret'], c['request_n'], c['request_act'], 200, c['now'])
      expect(json['ok']).to be true
      expect { described_class.verify_response(c['raw'], c['sig'], c['kid'], 'k1', vectors['secret'], '0' * 32, c['request_act'], 200, c['now']) }.to raise_error(described_class::Untrusted)
      expect { described_class.verify_response(c['raw'], c['sig'], c['kid'], 'k1', vectors['secret'], c['request_n'], 'state.get', 200, c['now']) }.to raise_error(described_class::Untrusted)
      expect { described_class.verify_response(c['raw'], c['sig'], 'k0', 'k1', vectors['secret'], c['request_n'], c['request_act'], 200, c['now']) }.to raise_error(described_class::Untrusted)
      expect { described_class.verify_response(c['raw'], c['sig'], c['kid'], 'k1', vectors['secret'], c['request_n'], c['request_act'], 200, c['now'] + 121) }.to raise_error(described_class::Untrusted)
    end
  end

  describe '.config' do
    it 'accepts https hosts and loopback only, never a path or login part' do
      expect(described_class.clean_url('https://site.example/')).to eq 'https://site.example'
      expect(described_class.clean_url('http://127.0.0.1:8080')).to eq 'http://127.0.0.1:8080'
      ['http://site.example', 'https://user@site.example', 'https://site.example/x', 'http://10.0.0.1:80', 'https://127.0.0.1'].each do |bad|
        expect(described_class.clean_url(bad)).to eq(''), bad
      end
    end

    it 'is not configured with a short secret' do
      ClimateControl.modify(GHOSTSOZIALS_SITE_SECRET: 'short') { expect(described_class.configured?).to be false }
    end

    it 'is not configured with a placeholder secret (fewer than 16 different characters, same rule as the website)' do
      ClimateControl.modify(GHOSTSOZIALS_SITE_SECRET: 'a' * 64) { expect(described_class.configured?).to be false }
      ClimateControl.modify(GHOSTSOZIALS_SITE_SECRET: 'CHANGE_ME' * 6) { expect(described_class.configured?).to be false }
    end
  end

  describe '.call' do
    it 'sends a signed request and returns the verified answer' do
      stub_open_site
      answer = described_class.call('state.get')
      expect(answer).to include('ok' => true, 'panic' => false)
      expect(a_request(:post, "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php").with { |r| r.headers['X-Gn-Kid'] == 'k1' && JSON.parse(r.body).values_at('t', 'act') == %w(q state.get) }).to have_been_made.once
    end

    it 'does not let parameters overwrite the fixed fields' do
      stub_open_site
      described_class.call('state.get', { 't' => 'x', 'n' => 'y', 'act' => 'z' })
      expect(a_request(:post, "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php").with { |r| JSON.parse(r.body).values_at('t', 'act') == %w(q state.get) }).to have_been_made
    end

    it 'treats an answer without signature as untrusted' do
      stub_request(:post, "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php").to_return(status: 200, body: '{"ok":true}')
      expect { described_class.call('state.get') }.to raise_error(described_class::Untrusted)
    end

    it 'treats an answer for another request as untrusted (replayed ok:true)' do
      old = nil
      stub_request(:post, "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php").to_return do |request|
        n = old || JSON.parse(request.body)['n']
        old = n
        body = JSON.generate({ 't' => 'r', 'n' => n, 'ts' => Time.now.to_i, 'act' => 'state.get', 'ok' => true })
        { status: 200, body: body, headers: { 'X-GN-Kid' => 'k1', 'X-GN-Sig' => Ghostnode::SiteApi.sign(body, site_key(described_class::CTX_TO_SOZ)) } }
      end
      expect(described_class.call('state.get')['ok']).to be true
      expect { described_class.call('state.get') }.to raise_error(described_class::Untrusted)
    end

    it 'rejects an answer signed with the wrong direction key' do
      stub_request(:post, "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php").to_return do |request|
        body = JSON.generate({ 't' => 'r', 'n' => JSON.parse(request.body)['n'], 'ts' => Time.now.to_i, 'act' => 'state.get', 'ok' => true })
        { status: 200, body: body, headers: { 'X-GN-Kid' => 'k1', 'X-GN-Sig' => Ghostnode::SiteApi.sign(body, site_key(described_class::CTX_TO_SITE)) } }
      end
      expect { described_class.call('state.get') }.to raise_error(described_class::Untrusted)
    end

    it 'does not follow redirects' do
      stub_request(:post, "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php").to_return(status: 302, headers: { 'Location' => 'https://evil.example/' })
      expect { described_class.call('state.get') }.to raise_error(described_class::Untrusted)
      expect(a_request(:any, 'https://evil.example/')).to_not have_been_made
    end

    it 'is unreachable on a timeout and then fails fast for a few seconds' do
      stub = stub_request(:post, "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php").to_timeout
      expect { described_class.call('state.get') }.to raise_error(described_class::Unreachable)
      expect { described_class.call('state.get') }.to raise_error(described_class::Unreachable, /circuit/)
      expect(stub).to have_been_requested.once
    end

    it 'raises Rejected for a signed non-200 answer' do
      stub_site { |_act, _body| [403, { 'ok' => false, 'error' => 'stale' }] }
      expect { described_class.call('state.get') }.to raise_error(described_class::Rejected, /stale/)
    end

    it 'refuses unknown acts and missing configuration' do
      expect { described_class.call('user.delete') }.to raise_error(ArgumentError)
      ClimateControl.modify(GHOSTSOZIALS_SITE_URL: nil) { expect { described_class.call('state.get') }.to raise_error(described_class::NotConfigured) }
    end
  end

  describe '.receive' do
    before { stub_open_site }

    it 'answers ping signed and bound to the request' do
      raw, sig, kid = site_request('ping')
      reply = described_class.receive(raw, sig, kid)
      expect(reply[0]).to eq 200
      expect(JSON.parse(reply[1])).to include('t' => 'r', 'act' => 'ping', 'ok' => true)
      expect(verify_reply(reply, raw)).to be true
    end

    it 'accepts the previous key during rotation and answers with that key id' do
      raw, sig, kid = site_request('ping', kid: 'k0', secret: GhostnodeSiteHelpers::SECRET_PREV)
      reply = described_class.receive(raw, sig, kid)
      expect(reply[0]).to eq 200
      expect(reply[2]).to eq 'k0'
      expect(Ghostnode::SiteApi.sig_ok?(reply[1], reply[3], site_key(described_class::CTX_TO_SITE, GhostnodeSiteHelpers::SECRET_PREV))).to be true
    end

    it 'answers a bad signature, a changed body, an unknown key id and the previous key under the current id unsigned with 401' do
      raw, sig, kid = site_request('ping')
      [[raw, sig.reverse, kid], [raw.sub('ping', 'pang'), sig, kid], [raw, sig, 'k9'],
       [*site_request('ping', secret: GhostnodeSiteHelpers::SECRET_PREV).first(2), 'k1']].each do |args|
        code, body, reply_kid, reply_sig = described_class.receive(*args)
        expect([code, reply_kid, reply_sig]).to eq [401, nil, nil]
        expect(JSON.parse(body)).to eq('ok' => false, 'error' => 'bad_auth')
      end
    end

    it 'rejects the wrong direction (a body signed with the GhostSocials key)' do
      raw = JSON.generate({ 't' => 'q', 'act' => 'ping', 'ts' => Time.now.to_i, 'n' => SecureRandom.hex(16) })
      expect(described_class.receive(raw, sign_for_site(raw), 'k1')[0]).to eq 401
    end

    it 'rejects stale and future timestamps (+-120 s) with a signed answer' do
      [-121, 121].each do |offset|
        raw, sig, kid = site_request('ping', ts: Time.now.to_i + offset)
        reply = described_class.receive(raw, sig, kid)
        expect(reply[0]).to eq 403
        expect(JSON.parse(reply[1])['error']).to eq 'stale'
        expect(verify_reply(reply, raw)).to be true
      end
      raw, sig, kid = site_request('ping', ts: Time.now.to_i - 119)
      expect(described_class.receive(raw, sig, kid)[0]).to eq 200
    end

    it 'accepts every nonce only once' do
      raw, sig, kid = site_request('ping')
      expect(described_class.receive(raw, sig, kid)[0]).to eq 200
      second = described_class.receive(raw, sig, kid)
      expect(second[0]).to eq 403
      expect(JSON.parse(second[1])['error']).to eq 'replay'
    end

    it 'rejects type r, unknown acts, bad nonces and oversized bodies' do
      raw, sig, kid = site_request('ping', t: 'r')
      expect(described_class.receive(raw, sig, kid)[0]).to eq 400
      raw, sig, kid = site_request('user.delete')
      expect(JSON.parse(described_class.receive(raw, sig, kid)[1])['error']).to eq 'unknown_act'
      raw, sig, kid = site_request('ping', n: 'short')
      expect(described_class.receive(raw, sig, kid)[0]).to eq 400
      expect(described_class.receive('x' * 65_537, 'x', 'k1')[0]).to eq 413
    end

    it 'fails closed when Redis cannot store the nonce' do
      allow(RedisConnection).to receive(:with).and_raise(Redis::BaseError)
      raw, sig, kid = site_request('ping')
      expect(described_class.receive(raw, sig, kid)[0]).to eq 503
    end

    it 'is a 503 when not configured' do
      ClimateControl.modify(GHOSTSOZIALS_SITE_SECRET: nil) do
        raw, sig, kid = site_request('ping')
        expect(described_class.receive(raw, sig, kid)[0]).to eq 503
      end
    end
  end
end
