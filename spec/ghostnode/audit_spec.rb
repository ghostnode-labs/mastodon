# frozen_string_literal: true

require 'rails_helper'

# GhostNode: audit trail on the website (stage R1b).
RSpec.describe Ghostnode::Audit, :ghostnode do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  let(:site_url) { "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php" }

  describe 'moderation log entries' do
    let(:moderator) { ghostnode_user(sub: '42') }

    it 'queue an audit.write with the GhostID number, a fixed action code and no personal data' do
      Admin::ActionLog.create!(account: moderator.account, action: :suspend, target: Fabricate(:account))
      job = Ghostnode::AuditWorker.jobs.last
      payload = job['args'].first
      expect(payload).to include('sub' => '42', 'action' => 'mod.suspend', 'level' => 'security')
      expect(payload['target']).to match(/\Aaccount:\d+\z/)
      expect(payload['meta'].keys).to contain_exactly('target_type', 'target_id')
    end

    it 'do nothing without configuration' do
      ClimateControl.modify(GHOSTSOZIALS_SITE_SECRET: nil) do
        expect { Admin::ActionLog.create!(account: moderator.account, action: :suspend, target: Fabricate(:account)) }.to_not change(Ghostnode::AuditWorker.jobs, :size)
      end
    end

    it 'never break the moderation action when queuing fails' do
      allow(Ghostnode::AuditWorker).to receive(:perform_async).and_raise(StandardError)
      expect { Admin::ActionLog.create!(account: moderator.account, action: :suspend, target: Fabricate(:account)) }.to_not raise_error
    end
  end

  describe '.build' do
    it 'sanitises action, target and meta to the rules of the website' do
      payload = described_class.build('Mod Suspend!', "x\ny" * 100, '42', { 'ok_key' => "a\nb", 'Bad Key' => 1, 'nested' => { 'a' => 1 }, 'n' => 5 }, 'nonsense')
      expect(payload['action']).to eq 'mod_suspend_'
      expect(payload['target'].length).to be <= 120
      expect(payload['target']).to_not include("\n")
      expect(payload['meta']).to eq('ok_key' => 'a b', 'n' => 5)
      expect(payload['level']).to eq 'info'
    end

    it 'refuses an action that cannot be valid' do
      expect(described_class.build('', 't', nil, {}, 'info')).to be_nil
    end

    it 'leaves out sub when it is not a GhostID number' do
      expect(described_class.build('a.b', 't', 'abc', {}, 'info')).to_not have_key('sub')
    end
  end
end

RSpec.describe Ghostnode::AuditWorker, :ghostnode do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  let(:site_url) { "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php" }
  let(:payload) { { 'sub' => '42', 'action' => 'mod.suspend', 'target' => 'account:1', 'meta' => { 'target_id' => 1 }, 'level' => 'security', 'extra' => 'x' } }

  it 'sends audit.write with the fixed fields only' do
    stub_open_site
    described_class.new.perform(payload)
    expect(a_request(:post, site_url).with do |r|
      b = JSON.parse(r.body)
      b['act'] == 'audit.write' && b['action'] == 'mod.suspend' && !b.key?('extra')
    end).to have_been_made
  end

  it 'raises on an outage so that Sidekiq retries (never dropped)' do
    stub_request(:post, site_url).to_timeout
    expect { described_class.new.perform(payload) }.to raise_error(Ghostnode::SiteApi::Unreachable)
  end

  it 'raises when the website answers no' do
    stub_site { |_a, _b| { 'ok' => false, 'error' => 'internal' } }
    expect { described_class.new.perform(payload) }.to raise_error(Ghostnode::SiteApi::Rejected)
  end

  it 'raises on a server error and drops an entry the website calls invalid (HTTP 400)' do
    stub_site { |_a, _b| [500, { 'ok' => false, 'error' => 'internal' }] }
    expect { described_class.new.perform(payload) }.to raise_error(Ghostnode::SiteApi::Rejected)
    stub_site { |_a, _b| [400, { 'ok' => false, 'error' => 'bad_action' }] }
    expect { described_class.new.perform(payload) }.to_not raise_error
  end
end
