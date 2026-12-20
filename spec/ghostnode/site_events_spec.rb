# frozen_string_literal: true

require 'rails_helper'

# GhostNode: POST /siteapi - what the website tells GhostSocials (stage R1b).
RSpec.describe 'Ghostnode /siteapi', :ghostnode, type: :request do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  let(:site_url) { "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php" }
  let(:user) { ghostnode_user(sub: '42') }

  def send_siteapi(act, params = {}, **)
    raw, sig, kid = site_request(act, params, **)
    post '/siteapi', params: raw, headers: { 'CONTENT_TYPE' => 'application/json', 'X-GN-Sig' => sig, 'X-GN-Kid' => kid }
    [raw, response]
  end

  before { stub_open_site }

  it 'answers ping signed, without cookies and without a CSRF token' do
    raw, res = send_siteapi('ping')
    expect(res).to have_http_status(200)
    expect(res.headers['X-GN-Kid']).to eq 'k1'
    expect(Ghostnode::SiteApi.sig_ok?(res.body, res.headers['X-GN-Sig'], site_key(Ghostnode::SiteApi::CTX_TO_SITE))).to be true
    expect(JSON.parse(res.body)).to include('n' => JSON.parse(raw)['n'], 'ok' => true)
    expect(res.headers['Set-Cookie']).to be_nil
  end

  it 'refuses a bad signature with 401 and no details' do
    raw, = site_request('ping')
    post '/siteapi', params: raw, headers: { 'CONTENT_TYPE' => 'application/json', 'X-GN-Sig' => 'x' * 43, 'X-GN-Kid' => 'k1' }
    expect(response).to have_http_status(401)
    expect(response.headers['X-GN-Sig']).to be_nil
  end

  it 'refuses a replayed request' do
    raw, sig, kid = site_request('ping')
    2.times { post '/siteapi', params: raw, headers: { 'CONTENT_TYPE' => 'application/json', 'X-GN-Sig' => sig, 'X-GN-Kid' => kid } }
    expect(response).to have_http_status(403)
  end

  it 'only accepts POST' do
    get '/siteapi'
    expect(response).to have_http_status(404)
  end

  describe 'user.changed' do
    let!(:token) { Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: 'read write') }
    let!(:session) { Fabricate(:session_activation, user: user) }

    %w(ban deleted 2fa active sessions).each do |field|
      it "ends sessions and revokes tokens on #{field}" do
        send_siteapi('user.changed', { 'sub' => '42', 'field' => field })
        expect(response).to have_http_status(200)
        expect(token.reload.revoked_at).to be_present
        expect(SessionActivation.where(user_id: user.id)).to be_empty
      end
    end

    %w(roles perms name).each do |field|
      it "only refreshes the cache on #{field}" do
        send_siteapi('user.changed', { 'sub' => '42', 'field' => field })
        expect(response).to have_http_status(200)
        expect(token.reload.revoked_at).to be_nil
        expect(SessionActivation.where(user_id: user.id)).to_not be_empty
      end
    end

    it 'clears the cached gate answer of that account' do
      Ghostnode::Gate.check('42', 'access')
      send_siteapi('user.changed', { 'sub' => '42', 'field' => 'roles' })
      Ghostnode::Gate.check('42', 'access')
      expect(a_request(:post, site_url).with { |r| JSON.parse(r.body)['act'] == 'gate.check' }).to have_been_made.twice
    end

    it 'validates sub and field' do
      send_siteapi('user.changed', { 'sub' => 'x', 'field' => 'ban' })
      expect(JSON.parse(response.body)['error']).to eq 'bad_sub'
      send_siteapi('user.changed', { 'sub' => '42', 'field' => 'admin' })
      expect(JSON.parse(response.body)['error']).to eq 'bad_field'
    end

    it 'is fine for an account that never signed in' do
      send_siteapi('user.changed', { 'sub' => '9999', 'field' => 'ban' })
      expect(response).to have_http_status(200)
    end
  end

  describe 'state.changed' do
    let(:account) { user.account }

    it 'turns 18+ off at once on panic, from the very next check' do
      stub_open_site(gates: { adult: { 'ok' => true, 'reason' => '', 'ttl' => 15 } })
      expect(Ghostnode::Gate.adult?(account)).to be true
      stub_site { |act, _b| act == 'state.get' ? { 'ok' => true, 'panic' => true, 'adult_off' => true, 'maintenance' => false } : { 'ok' => true, 'reason' => '', 'ttl' => 15 } }
      send_siteapi('state.changed', { 'field' => 'panic' })
      expect(response).to have_http_status(200)
      expect(Ghostnode::Gate.adult?(account)).to be false
    end

    it 'turns 18+ off when the website cannot be asked after the change' do
      stub_open_site(gates: { adult: { 'ok' => true, 'reason' => '', 'ttl' => 15 } })
      expect(Ghostnode::Gate.adult?(account)).to be true
      raw, sig, kid = site_request('state.changed', { 'field' => 'panic' })
      stub_request(:post, site_url).to_timeout
      post '/siteapi', params: raw, headers: { 'CONTENT_TYPE' => 'application/json', 'X-GN-Sig' => sig, 'X-GN-Kid' => kid }
      expect(response).to have_http_status(200)
      expect(Ghostnode::Gate.adult?(account)).to be false
    end

    it 'rejects unknown fields' do
      send_siteapi('state.changed', { 'field' => 'everything' })
      expect(JSON.parse(response.body)['error']).to eq 'bad_field'
    end
  end

  describe 'club.sync' do
    it 'validates and starts the club sync (only the club number goes into the job, never data of the message)' do
      send_siteapi('club.sync', { 'club' => 7, 'op' => 'upsert', 'name' => 'ignored' })
      expect(response).to have_http_status(200)
      expect(Ghostnode::ClubSyncWorker.jobs.pluck('args')).to eq [[7]]
      send_siteapi('club.sync', { 'club' => '7', 'op' => 'upsert' })
      expect(response).to have_http_status(400)
      send_siteapi('club.sync', { 'club' => 7, 'op' => 'drop' })
      expect(response).to have_http_status(400)
      expect(Ghostnode::ClubSyncWorker.jobs.size).to eq 1
    end

    it 'answers but starts nothing when clubs are switched off' do
      ClimateControl.modify(GHOSTNODE_CLUBS: 'false') { send_siteapi('club.sync', { 'club' => 7, 'op' => 'remove' }) }
      expect(response).to have_http_status(200)
      expect(Ghostnode::ClubSyncWorker.jobs).to be_empty
    end
  end
end
