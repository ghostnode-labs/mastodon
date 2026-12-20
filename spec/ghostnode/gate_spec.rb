# frozen_string_literal: true

require 'rails_helper'

# GhostNode: gates, fail closed, 5-minute write limit, panic (stage R1b).
RSpec.describe Ghostnode::Gate, :ghostnode do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  let(:site_url) { "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php" }

  describe '.check' do
    it 'asks the website and trusts only an ok:true answer' do
      stub_open_site(gates: { moderate: { 'ok' => false, 'reason' => 'forbidden', 'ttl' => 15 } })
      expect(described_class.check('42', 'access')).to have_attributes(ok: true)
      expect(described_class.check('42', 'moderate')).to have_attributes(ok: false, reason: 'forbidden', unreachable: false)
    end

    it 'treats a missing or odd ok field as no' do
      stub_site { |_act, _body| { 'reason' => '', 'ttl' => 15 } }
      expect(described_class.check('42', 'access').ok?).to be false
      stub_site { |_act, _body| { 'ok' => 'true', 'ttl' => 15 } }
      expect(described_class.check('43', 'access').ok?).to be false
    end

    it 'caches for the ttl of the website (at most 15 s) and not longer' do
      stub = stub_open_site
      travel_to(Time.zone.parse('2026-12-20 12:00:00')) do
        described_class.check('42', 'access')
        described_class.check('42', 'access')
        expect(a_request(:post, site_url)).to have_been_made.once
        travel 16.seconds
        described_class.check('42', 'access')
        expect(a_request(:post, site_url)).to have_been_made.twice
      end
      expect(stub).to be_present
    end

    it 'caps a long ttl at 15 s and does not cache ttl 0' do
      stub_site { |_act, _body| { 'ok' => true, 'reason' => '', 'ttl' => 3600 } }
      travel_to(Time.zone.parse('2026-12-20 12:00:00')) do
        described_class.check('42', 'access')
        travel 16.seconds
        described_class.check('42', 'access')
        expect(a_request(:post, site_url)).to have_been_made.twice
      end
      stub_site { |_act, _body| { 'ok' => true, 'reason' => '', 'ttl' => 0 } }
      described_class.check('50', 'access')
      described_class.check('50', 'access')
      expect(a_request(:post, site_url).with { |r| JSON.parse(r.body)['sub'] == '50' }).to have_been_made.twice
    end

    it 'rejects bad sub and unknown areas without asking the website' do
      stub_open_site
      expect(described_class.check('0; drop', 'access').ok?).to be false
      expect(described_class.check('42', 'owner').ok?).to be false
      expect(a_request(:post, site_url)).to_not have_been_made
    end

    %w(access moderate admin adult).each do |area|
      it "fails closed for #{area} when the website does not answer (timeout)" do
        stub_request(:post, site_url).to_timeout
        expect(described_class.check('42', area)).to have_attributes(ok: false, unreachable: true)
      end
    end

    it 'fails closed on an answer that is not signed' do
      stub_request(:post, site_url).to_return(status: 200, body: '{"ok":true,"reason":"","ttl":15}')
      expect(described_class.check('42', 'moderate')).to have_attributes(ok: false, unreachable: true)
    end

    it 'forgets the cache on user.changed and state.changed' do
      stub_open_site
      described_class.check('42', 'access')
      described_class.invalidate_user('42')
      described_class.check('42', 'access')
      expect(a_request(:post, site_url)).to have_been_made.twice
      described_class.invalidate_all
      described_class.check('42', 'access')
      expect(a_request(:post, site_url)).to have_been_made.times(3)
    end
  end

  describe 'write limit of 5 minutes' do
    it 'allows writing for 5 minutes after the last positive answer while the website is down, then nobody' do
      travel_to(Time.zone.parse('2026-12-20 12:00:00')) do
        stub_open_site
        expect(described_class.check('42', 'write').ok?).to be true
        stub_request(:post, site_url).to_timeout
        travel 60.seconds # cache expired, website down
        Rails.cache.clear
        RedisConnection.with { |r| r.del('ghostnode:siteapi:down_until') }
        result = described_class.check('42', 'write')
        expect(result).to have_attributes(ok: true, reason: 'stale')
        travel 4.minutes
        expect(described_class.check('42', 'write').ok?).to be true
        travel 1.minute
        expect(described_class.check('42', 'write')).to have_attributes(ok: false, unreachable: true)
      end
    end

    it 'never allows writing for an account the website has not confirmed recently, even a minute after an outage began' do
      stub_request(:post, site_url).to_timeout
      expect(described_class.check('77', 'write')).to have_attributes(ok: false, unreachable: true)
    end

    it 'does not extend the stale grace to reading-only gates, moderation, admin or the adult gate' do
      stub_open_site
      %w(moderate admin adult).each { |area| described_class.check('42', area) }
      stub_request(:post, site_url).to_timeout
      travel_to(30.seconds.from_now) do
        %w(moderate admin adult).each { |area| expect(described_class.check('42', area).ok?).to be false }
      end
    end

    it 'does not allow stale writing after the website said no (ban)' do
      stub_site { |act, _body| act == 'gate.check' ? { 'ok' => false, 'reason' => 'banned', 'ttl' => 15 } : { 'ok' => true } }
      expect(described_class.check('42', 'write')).to have_attributes(ok: false, reason: 'banned')
      stub_request(:post, site_url).to_timeout
      travel_to(1.minute.from_now) { expect(described_class.check('42', 'write').ok?).to be false }
    end

    it 'cuts the grace at once after user.changed' do
      stub_open_site
      described_class.check('42', 'write')
      described_class.invalidate_user('42')
      stub_request(:post, site_url).to_timeout
      travel_to(1.minute.from_now) { expect(described_class.check('42', 'write').ok?).to be false }
    end

    it 'does not keep a positive answer that crossed a user.changed (ban arrives while the check is running)' do
      stub_site do |act, _body|
        described_class.invalidate_user('42') if act == 'gate.check' # user.changed arrives during the call
        { 'ok' => true, 'reason' => '', 'ttl' => 15 }
      end
      expect(described_class.check('42', 'write').ok?).to be true
      stub_request(:post, site_url).to_timeout
      travel_to(1.minute.from_now) { expect(described_class.check('42', 'write').ok?).to be false }
    end
  end

  describe '.state and .adult?' do
    let(:account) { ghostnode_user.account }

    it 'is 18+ off while the website is unreachable and treats this as panic' do
      stub_request(:post, site_url).to_timeout
      expect(described_class.state).to include('panic' => true, 'adult_off' => true, 'degraded' => true)
      expect(described_class.adult?(account)).to be false
    end

    it 'says yes only when state is calm and the website says yes' do
      stub_open_site(gates: { adult: { 'ok' => true, 'reason' => '', 'ttl' => 15 } })
      expect(described_class.adult?(account)).to be true
    end

    it 'says no on denial, panic, adult_off and missing GhostID identity' do
      stub_open_site(gates: { adult: { 'ok' => false, 'reason' => 'denied', 'ttl' => 15 } })
      expect(described_class.adult?(account)).to be false
      stub_site { |act, _body| act == 'state.get' ? { 'ok' => true, 'panic' => true, 'adult_off' => true, 'maintenance' => false } : { 'ok' => true, 'ttl' => 15 } }
      described_class.invalidate_all
      expect(described_class.adult?(account)).to be false
      stub_site { |act, _body| act == 'state.get' ? { 'ok' => true, 'panic' => false, 'adult_off' => true } : { 'ok' => true, 'ttl' => 15 } }
      described_class.invalidate_all
      expect(described_class.adult?(account)).to be false
      stub_open_site
      expect(described_class.adult?(Fabricate(:account))).to be false
      expect(described_class.adult?(nil)).to be false
    end

    it 'treats missing state fields as panic (fail closed)' do
      stub_site { |_act, _body| { 'ok' => true } }
      expect(described_class.state).to include('panic' => true, 'adult_off' => true)
    end

    it 'is always no when the gate is not enabled' do
      stub_open_site
      ClimateControl.modify(GHOSTNODE_GATE: nil) { expect(described_class.adult?(account)).to be false }
    end

    it 'asks the website fresh every time (no cache for the adult gate)' do
      stub_open_site
      2.times { described_class.adult?(account) }
      expect(a_request(:post, site_url).with { |r| JSON.parse(r.body)['area'] == 'adult' }).to have_been_made.twice
    end
  end

  describe '.area_for' do
    it 'maps controllers to gate areas' do
      expect(described_class.area_for('api/v1/statuses', 'POST')).to eq 'write'
      expect(described_class.area_for('api/v1/timelines/home', 'GET')).to eq 'access'
      expect(described_class.area_for('admin/reports', 'GET')).to eq 'moderate'
      expect(described_class.area_for('admin/settings/branding', 'GET')).to eq 'admin'
      expect(described_class.area_for('api/v1/admin/accounts', 'POST')).to eq 'moderate'
      expect(described_class.area_for('api/v1/admin/ip_blocks', 'GET')).to eq 'admin'
    end
  end
end
