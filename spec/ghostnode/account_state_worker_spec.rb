# frozen_string_literal: true

require 'rails_helper'

# GhostNode: ban / deletion on the website reaches the account and its pending jobs (stage R5a).
RSpec.describe Ghostnode::AccountStateWorker, :ghostnode do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  let(:user) { ghostnode_user(sub: '42') }
  let(:account) { user.account }
  let(:state) { { 'ok' => true, 'found' => true, 'active' => true, 'banned' => false, 'deleted' => false, 'twofa_ok' => true, 'perms' => [], 'level' => '' } }

  before { user }

  def site_says(answer)
    stub_site { |act, _b| act == 'user.get' ? state.merge(answer) : { 'ok' => true } }
  end

  describe 'a ban' do
    before do
      give_role(user, Ghostnode::Roles.role_for('moderation'))
      site_says('banned' => true, 'active' => false)
    end

    it 'suspends the account, takes the role away and queues the clean-up' do
      described_class.new.perform('42')
      expect(account.reload).to be_suspended
      expect(account).to be_suspension_origin_local
      expect(user.reload.role_id).to be_nil
      expect(Admin::SuspensionWorker.jobs.pluck('args')).to include([account.id])
      expect(Ghostnode::SiteSuspension.marked?(account)).to be true
      expect(Ghostnode::AuditWorker.jobs.map { |j| j['args'].first['action'] }).to include('account.site_suspend')
    end

    it 'cancels scheduled posts and imports with their queued jobs' do
      scheduled = Fabricate(:scheduled_status, account: account)
      import = Fabricate(:bulk_import, account: account)
      other = Fabricate(:scheduled_status, account: Fabricate(:account))
      Sidekiq::Testing.disable! do
        Sidekiq::ScheduledSet.new.clear
        PublishScheduledStatusWorker.perform_in(1.hour, scheduled.id)
        PublishScheduledStatusWorker.perform_in(1.hour, other.id)
        BulkImportWorker.perform_in(1.hour, import.id)
        described_class.new.perform('42')
        remaining = Sidekiq::ScheduledSet.new.map { |j| [j.klass, j.args] }
        expect(remaining).to eq [['PublishScheduledStatusWorker', [other.id]]]
        Sidekiq::ScheduledSet.new.clear
      end
      expect(ScheduledStatus.exists?(scheduled.id)).to be false
      expect(ScheduledStatus.exists?(other.id)).to be true
      expect(BulkImport.exists?(import.id)).to be false
    end

    it 'is repeatable (a second call changes nothing)' do
      2.times { described_class.new.perform('42') }
      expect(account.reload).to be_suspended
      expect(Admin::SuspensionWorker.jobs.size).to eq 1
    end

    it 'lifts the suspension again when the website lifts the ban' do
      described_class.new.perform('42')
      site_says({})
      Ghostnode::Gate.invalidate_user('42')
      described_class.new.perform('42')
      expect(account.reload).to_not be_suspended
      expect(Ghostnode::SiteSuspension.marked?(account)).to be false
      expect(Admin::UnsuspensionWorker.jobs.pluck('args')).to include([account.id])
    end

    it 'never lifts a suspension of a local moderator' do
      site_says({})
      account.suspend!(origin: :local)
      described_class.new.perform('42')
      expect(account.reload).to be_suspended
    end

    it 'never lifts a later suspension of a local moderator, even with a stale mark left over' do
      described_class.new.perform('42')
      account.reload.unsuspend! # a moderator lifts the site suspension by hand ...
      travel_to(1.minute.from_now) { account.reload.suspend!(origin: :local) } # ... and suspends again for own reasons
      site_says({})
      Ghostnode::Gate.invalidate_user('42')
      described_class.new.perform('42')
      expect(account.reload).to be_suspended
    end

    it 'keeps the data: an ordinary reversible suspension that Mastodon\'s 30-day purge leaves alone' do
      described_class.new.perform('42')
      expect(account.reload).to be_suspended_temporarily # other servers see "suspended", never "gone" (410)
      local_case = Fabricate(:account)
      local_case.suspend!(origin: :local)
      travel_to(31.days.from_now) do
        Admin::AccountDeletionWorker.clear
        Scheduler::SuspendedUserCleanupScheduler.new.perform
        expect(Admin::AccountDeletionWorker.jobs.pluck('args')).to eq [[local_case.id]] # moderator suspensions still purged
      end
      expect(Account.find(account.id)).to be_suspended
    end
  end

  describe 'Mastodon\'s purge loop' do
    it 'is still the one the guard replaces (fails when upstream renames or reshapes it)' do
      expect(Scheduler::SuspendedUserCleanupScheduler.private_method_defined?(:process_deletion_requests!)).to be true
      expect(Scheduler::SuspendedUserCleanupScheduler.ancestors.first).to eq Ghostnode::PurgeGuard
      expect(Scheduler::SuspendedUserCleanupScheduler::MAX_DELETIONS_PER_JOB).to be_a Integer
    end
  end

  describe 'an emergency account' do
    it 'is never suspended or deleted from here (audited); the gate still refuses it while the website answers' do
      user.update!(otp_required_for_login: true, otp_secret: User.generate_otp_secret)
      site_says('deleted' => true, 'active' => false)
      ClimateControl.modify(GHOSTNODE_EMERGENCY_USER_IDS: user.id.to_s) { described_class.new.perform('42') }
      expect(account.reload).to_not be_suspended
      expect(Ghostnode::AuditWorker.jobs.map { |j| j['args'].first['action'] }).to include('account.site_state_skipped')
    end
  end

  describe 'a deletion' do
    it 'suspends the account, cancels the jobs and leaves the deletion to Mastodon\'s 30-day clean-up' do
      site_says('deleted' => true, 'active' => false)
      scheduled = Fabricate(:scheduled_status, account: account)
      described_class.new.perform('42')
      expect(account.reload).to be_suspended_temporarily
      expect(ScheduledStatus.exists?(scheduled.id)).to be false
      expect(AccountDeletionWorker.jobs).to be_empty # nothing is destroyed at once (the website also says "deleted" for a number it cannot find)
      expect(Ghostnode::AuditWorker.jobs.map { |j| j['args'].first['action'] }).to include('account.site_delete')
    end

    it 'is never lifted by the website again (only by hand within the 30 days)' do
      site_says('deleted' => true, 'active' => false)
      described_class.new.perform('42')
      site_says({})
      Ghostnode::Gate.invalidate_user('42')
      described_class.new.perform('42')
      expect(account.reload).to be_suspended
    end

    it 'starts the 30 days at the deletion when the account was banned before' do
      site_says('banned' => true, 'active' => false)
      travel_to(40.days.ago) { described_class.new.perform('42') }
      site_says('deleted' => true, 'active' => false)
      Ghostnode::Gate.invalidate_user('42')
      described_class.new.perform('42')
      expect(account.reload.deletion_request.due_at).to be > 29.days.from_now
      Scheduler::SuspendedUserCleanupScheduler.new.perform
      expect(Admin::AccountDeletionWorker.jobs).to be_empty
    end

    it 'sends the Delete of the actor to the followers when the clean-up runs after 30 days' do
      remote = Fabricate(:account, domain: 'follower.example', protocol: :activitypub, inbox_url: 'https://follower.example/inbox', username: 'f')
      Fabricate(:follow, account: remote, target_account: account)
      site_says('deleted' => true, 'active' => false)
      stub_request(:post, 'https://follower.example/inbox').to_return(status: 202)
      described_class.new.perform('42')
      travel_to(31.days.from_now) do
        Scheduler::SuspendedUserCleanupScheduler.new.perform
        expect(Admin::AccountDeletionWorker.jobs.pluck('args')).to eq [[account.id]]
        ActivityPub::DeliveryWorker.clear
        Admin::AccountDeletionWorker.drain
      end
      expect(ActivityPub::DeliveryWorker.jobs.size).to be >= 1
      expect(JSON.parse(ActivityPub::DeliveryWorker.jobs.last['args'].first)['type']).to eq 'Delete'
    end
  end

  describe 'an active account' do
    it 'only brings the role in line' do
      site_says('level' => 'admin')
      described_class.new.perform('42')
      expect(account.reload).to_not be_suspended
      expect(user.reload.role.name).to eq 'GhostNode Admin'
    end
  end

  describe 'when the website is silent' do
    it 'decides nothing and fails so that Sidekiq retries' do
      stub_request(:post, "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php").to_timeout
      expect { described_class.new.perform('42') }.to raise_error(described_class::SiteSilent)
      expect(account.reload).to_not be_suspended
    end

    it 'ignores a number without a local account' do
      expect { described_class.new.perform('999') }.to_not raise_error
    end
  end

  describe 'user.changed on /siteapi' do
    it 'queues the worker for ban, deletion and rights, not for a name change' do
      user
      stub_open_site
      %w(ban deleted perms).each { |field| Ghostnode::SiteEvents.user_changed('sub' => '42', 'field' => field) }
      Ghostnode::SiteEvents.user_changed('sub' => '42', 'field' => 'name')
      expect(described_class.jobs.size).to eq 3
    end
  end
end
