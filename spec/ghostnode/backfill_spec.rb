# frozen_string_literal: true

require 'rails_helper'

# GhostNode fork: backfill of remote accounts' older posts.
RSpec.describe Ghostnode::Backfill do
  let(:account) { Fabricate(:account, domain: 'remote.example', protocol: :activitypub, uri: 'https://remote.example/users/bob', outbox_url: 'https://remote.example/users/bob/outbox') }
  let(:user) { Fabricate(:user) }

  before { Sidekiq::Worker.clear_all }

  describe 'settings' do
    it 'is off by default with a limit of 40' do
      expect(described_class.enabled?).to be false
      expect(described_class.limit).to eq 40
    end

    it 'falls back to 40 for out-of-range limits' do
      Setting.ghostnode_backfill_limit = 5000
      expect(described_class.limit).to eq 40
      Setting.ghostnode_backfill_limit = 25
      expect(described_class.limit).to eq 25
    end
  end

  describe 'follow trigger' do
    it 'enqueues nothing when the setting is off' do
      FollowService.new.call(user.account, account)
      expect(Ghostnode::BackfillAccountWorker.jobs).to be_empty
    end

    it 'enqueues once when a local user follows a remote account' do
      Setting.ghostnode_backfill_enabled = true
      FollowService.new.call(user.account, account)
      expect(Ghostnode::BackfillAccountWorker.jobs.pluck('args')).to eq [[account.id]]
    end

    it 'throttles to once per 24 hours per account' do
      Setting.ghostnode_backfill_enabled = true
      FollowService.new.call(user.account, account)
      FollowService.new.call(Fabricate(:account), account)
      expect(Ghostnode::BackfillAccountWorker.jobs.size).to eq 1
      expect(redis.ttl("ghostnode:backfill:#{account.id}")).to be_between(1, 24.hours.to_i)
    end

    it 'does not enqueue for local targets' do
      Setting.ghostnode_backfill_enabled = true
      FollowService.new.call(user.account, Fabricate(:account))
      expect(Ghostnode::BackfillAccountWorker.jobs).to be_empty
    end
  end

  describe 'hourly limit' do
    it 'allows 20 backfills per hour and skips the rest without burning the account slot' do
      Setting.ghostnode_backfill_enabled = true
      accounts = Array.new(21) do |i|
        Fabricate(:account, domain: "r#{i}.example", protocol: :activitypub, uri: "https://r#{i}.example/u", outbox_url: "https://r#{i}.example/o")
      end

      accounts.each { |a| described_class.enqueue(a) }

      expect(Ghostnode::BackfillAccountWorker.jobs.size).to eq 20
      expect(redis.exists?("ghostnode:backfill:#{accounts.last.id}")).to be false
    end
  end

  describe 'statuses endpoint trigger', type: :request do
    include_context 'with API authentication', oauth_scopes: 'read:statuses'

    before { Setting.ghostnode_backfill_enabled = true }

    it 'enqueues on the first page for a remote account with few statuses' do
      get "/api/v1/accounts/#{account.id}/statuses", headers: headers

      expect(response).to have_http_status(200)
      expect(Ghostnode::BackfillAccountWorker.jobs.pluck('args')).to eq [[account.id]]
    end

    it 'does not enqueue on later pages' do
      get "/api/v1/accounts/#{account.id}/statuses", params: { max_id: 1 }, headers: headers

      expect(Ghostnode::BackfillAccountWorker.jobs).to be_empty
    end

    it 'does not enqueue for accounts with enough statuses' do
      Setting.ghostnode_backfill_limit = 10
      Fabricate.times(10, :status, account: account)

      get "/api/v1/accounts/#{account.id}/statuses", headers: headers

      expect(Ghostnode::BackfillAccountWorker.jobs).to be_empty
    end

    it 'does not enqueue when logged out' do
      get "/api/v1/accounts/#{account.id}/statuses"

      expect(Ghostnode::BackfillAccountWorker.jobs).to be_empty
    end

    it 'does not enqueue when disabled' do
      Setting.ghostnode_backfill_enabled = false
      get "/api/v1/accounts/#{account.id}/statuses", headers: headers

      expect(Ghostnode::BackfillAccountWorker.jobs).to be_empty
    end

    it 'throttles repeated requests' do
      2.times { get "/api/v1/accounts/#{account.id}/statuses", headers: headers }

      expect(Ghostnode::BackfillAccountWorker.jobs.size).to eq 1
    end
  end

  describe 'admin form' do
    it 'accepts limits from 10 to 100 or blank' do
      expect(Form::AdminSettings.new(ghostnode_backfill_limit: '10')).to be_valid
      expect(Form::AdminSettings.new(ghostnode_backfill_limit: '100')).to be_valid
      expect(Form::AdminSettings.new(ghostnode_backfill_limit: '')).to be_valid
    end

    it 'rejects limits outside 10 to 100' do
      expect(Form::AdminSettings.new(ghostnode_backfill_limit: '9')).to_not be_valid
      expect(Form::AdminSettings.new(ghostnode_backfill_limit: '101')).to_not be_valid
    end

    it 'saves both settings with their types' do
      Form::AdminSettings.new(ghostnode_backfill_enabled: '1', ghostnode_backfill_limit: '60').save
      expect(Setting.ghostnode_backfill_enabled).to be true
      expect(Setting.ghostnode_backfill_limit).to eq 60
    end
  end
end
