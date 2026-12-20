# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: after user.changed (stage R5a) the account is brought in line with the website's decision:
#   - role: mapped from the website's rights (Ghostnode::Roles.sync);
#   - banned / not active: role off, account suspended (an ordinary, reversible Mastodon suspension, marked 'ban' so Mastodon's
#     30-day purge leaves it alone - Ghostnode::PurgeGuard), pending jobs of the account cancelled;
#   - lifted again: exactly the suspension this job made is lifted (never one by a local moderator, never a deletion);
#   - deleted: role off, account suspended and marked 'delete'; Mastodon's own clean-up deletes it after 30 days and federates
#     Delete(Actor) then (the website answers "deleted" also for a number it cannot find, so nothing is destroyed at once);
#   - emergency accounts (GHOSTNODE_EMERGENCY_USER_IDS, owner rule "never locked out") are never suspended or deleted from here;
#     the gate still refuses them whenever the website answers.
# The website's answer is fetched again; while it is silent the job fails and Sidekiq retries it (nothing is decided on a guess).
module Ghostnode
  class AccountStateWorker
    include Sidekiq::Worker

    sidekiq_options queue: 'default', retry: 12 # not behind the federation backlog of 'pull': a ban must take effect at once

    class SiteSilent < StandardError; end

    def perform(sub)
      identity = Identity.find_by(provider: Ghostnode::Gate::PROVIDER, uid: sub.to_s)
      user = identity&.user
      return if user.nil? || user.account.nil?

      state = Ghostnode::Gate.user_state(sub.to_s, cache: false)
      raise SiteSilent, 'user.get without answer' if state.nil?

      account = user.account
      if state['deleted'] == true
        protect_emergency(user, 'delete') || suspend!(account, 'delete')
      elsif state['active'] != true || state['banned'] == true
        protect_emergency(user, 'ban') || suspend!(account, 'ban')
      else
        lift!(account)
        Ghostnode::Roles.sync(user, state: state)
      end
    end

    private

    def protect_emergency(user, mode)
      return false unless Ghostnode::Gate.emergency_user?(user)

      Ghostnode::Audit.write(action: 'account.site_state_skipped', target: "user:#{user.id}", sub: Ghostnode::Gate.sub_for(user),
                             meta: { 'mode' => mode }, level: 'security')
      true
    end

    def suspend!(account, mode)
      Ghostnode::Roles.sync(account.user, state: { 'found' => true, 'active' => false }) # role off first

      mark = Ghostnode::SiteSuspension.current_for(account)
      if !account.suspended?
        account.suspend!(origin: :local, block_email: false)
        Ghostnode::SiteSuspension.record!(account.reload, mode)
        Admin::SuspensionWorker.perform_async(account.id)
        audit(account, mode)
      elsif mode == 'delete' && mark&.mode != 'delete'
        # banned before (or suspended by a local moderator) and now deleted: the 30 days start now
        account.deletion_request.nil? ? account.create_deletion_request! : account.deletion_request.update!(created_at: Time.now.utc)
        Ghostnode::SiteSuspension.record!(account, 'delete')
        audit(account, mode)
      end

      Ghostnode::AccountJobs.cancel(account) # after the suspension: if this fails, the retry finds the account suspended already
    end

    # only a 'ban' suspension that this worker made, with the same suspended_at, is lifted when the website lifts the ban
    def lift!(account)
      mark = Ghostnode::SiteSuspension.current_for(account)
      if mark.nil?
        Ghostnode::SiteSuspension.clear!(account) unless account.suspended? # stale mark (a moderator lifted it meanwhile)
        return
      end
      return unless mark.mode == 'ban'

      account.unsuspend!
      Ghostnode::SiteSuspension.clear!(account)
      Admin::UnsuspensionWorker.perform_async(account.id)
      Ghostnode::Audit.write(action: 'account.site_unsuspend', target: "account:#{account.id}", sub: Ghostnode::Gate.sub_for(account.user), level: 'security')
    end

    def audit(account, mode)
      action = mode == 'delete' ? 'account.site_delete' : 'account.site_suspend'
      Ghostnode::Audit.write(action: action, target: "account:#{account.id}", sub: Ghostnode::Gate.sub_for(account.user), level: 'security')
    end
  end
end
