# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
# SPDX-FileCopyrightText: 2016-2026 Eugen Rochko & other Mastodon contributors
# Ported-from: Mastodon app/workers/scheduler/suspended_user_cleanup_scheduler.rb @ v5.0.4 (ba8e15a133), AGPL-3.0-or-later
# Changes (2026-12-20): the loop of process_deletion_requests! with site bans excluded in the query.
#
# GhostNode (stage R5a): Mastodon purges every suspended account 30 days after the suspension (AccountDeletionRequest +
# Scheduler::SuspendedUserCleanupScheduler). A ban of the website can be temporary, so accounts suspended for a website ban
# (Ghostnode::SiteSuspension mode 'ban') are left out of that automatic purge; their data stays until the website lifts the ban
# or deletes the account. The suspension itself stays an ordinary (reversible) Mastodon suspension, so other servers see
# "suspended" and never "gone" (a 410 would make them delete our account and its followers on their side).
# Prepended to Scheduler::SuspendedUserCleanupScheduler from config/initializers/ghostnode_gate.rb (no upstream file change).
# Same loop as upstream, only with the bans excluded in the query (excluding them in the query keeps the oldest-first window
# from getting stuck on bans). spec/ghostnode/account_state_worker_spec.rb fails if upstream renames or reshapes the method.
module Ghostnode
  module PurgeGuard
    private

    def process_deletion_requests!
      requests = AccountDeletionRequest.where.not(account_id: Ghostnode::SiteSuspension.bans.select(:account_id)).reorder(id: :asc)
      requests.take(self.class::MAX_DELETIONS_PER_JOB).each do |deletion_request|
        next unless deletion_request.due_at.past?

        Admin::AccountDeletionWorker.perform_async(deletion_request.account_id)
      end
    end
  end
end
