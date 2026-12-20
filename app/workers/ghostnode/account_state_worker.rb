# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: after user.changed (stage R5a) the account is brought in line with the website's decision:
#   - role: mapped from the website's rights (Ghostnode::Roles.sync);
#   - banned / not active: pending jobs of the account are cancelled and the account is suspended;
#   - lifted again: the suspension this job made is lifted (never a suspension by a local moderator);
#   - deleted: pending jobs cancelled, account suspended and deleted (Delete(Actor) reaches the followers' servers).
# The website's answer is fetched again; while it is silent the job fails and Sidekiq retries it (nothing is decided on a guess).
module Ghostnode
  class AccountStateWorker
    include Sidekiq::Worker

    sidekiq_options queue: 'pull', retry: 12

    class SiteSilent < StandardError; end

    def perform(sub)
      identity = Identity.find_by(provider: Ghostnode::Gate::PROVIDER, uid: sub.to_s)
      user = identity&.user
      return if user.nil? || user.account.nil?

      state = Ghostnode::Gate.user_state(sub.to_s, cache: false)
      raise SiteSilent, 'user.get without answer' if state.nil?

      account = user.account
      if state['deleted'] == true
        delete!(account)
      elsif state['active'] != true || state['banned'] == true
        suspend!(account)
      else
        lift!(account)
        Ghostnode::Roles.sync(user, state: state)
      end
    end

    private

    def suspend!(account)
      Ghostnode::AccountJobs.cancel(account)
      Ghostnode::SiteSuspension.mark!(account) unless account.suspended?
      Ghostnode::Roles.sync(account.user, state: { 'found' => true, 'active' => false }) # role off first
      return if account.suspended?

      account.suspend!(origin: :local, block_email: false)
      Admin::SuspensionWorker.perform_async(account.id)
      Ghostnode::Audit.write(action: 'account.site_suspend', target: "account:#{account.id}", sub: Ghostnode::Gate.sub_for(account.user), level: 'security')
    end

    def delete!(account)
      Ghostnode::AccountJobs.cancel(account)
      Ghostnode::Roles.sync(account.user, state: { 'found' => false })
      account.suspend!(origin: :local, block_email: false) unless account.suspended?
      Ghostnode::SiteSuspension.mark!(account)
      AccountDeletionWorker.perform_async(account.id, { 'reserve_username' => true })
      Ghostnode::Audit.write(action: 'account.site_delete', target: "account:#{account.id}", sub: Ghostnode::Gate.sub_for(account.user), level: 'security')
    end

    # only a suspension that this worker made (the website banned) is lifted when the website lifts the ban
    def lift!(account)
      return unless account.suspended? && Ghostnode::SiteSuspension.marked?(account)
      return if account.permanently_unavailable?

      account.unsuspend!
      Ghostnode::SiteSuspension.clear!(account)
      Admin::UnsuspensionWorker.perform_async(account.id)
      Ghostnode::Audit.write(action: 'account.site_unsuspend', target: "account:#{account.id}", sub: Ghostnode::Gate.sub_for(account.user), level: 'security')
    end
  end
end
