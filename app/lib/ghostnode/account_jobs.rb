# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5a): what is still waiting for an account that the website banned or deleted must not run any more:
# scheduled posts (database rows + their Sidekiq jobs in the scheduled set) and imports (rows + queued jobs).
module Ghostnode
  module AccountJobs
    SCAN_LIMIT = 100_000

    module_function

    # Returns { scheduled: n, imports: n, jobs: n } (what was removed)
    def cancel(account)
      scheduled_ids = ScheduledStatus.where(account_id: account.id).pluck(:id)
      import_ids = BulkImport.where(account_id: account.id).pluck(:id)

      ScheduledStatus.where(id: scheduled_ids).delete_all
      BulkImport.where(id: import_ids).find_each(&:destroy)

      jobs = purge_jobs('PublishScheduledStatusWorker', scheduled_ids, Sidekiq::ScheduledSet.new) +
        purge_jobs('PublishScheduledStatusWorker', scheduled_ids, Sidekiq::RetrySet.new) +
        purge_jobs('BulkImportWorker', import_ids, Sidekiq::Queue.new('pull')) +
        purge_jobs('BulkImportWorker', import_ids, Sidekiq::ScheduledSet.new)
      { scheduled: scheduled_ids.size, imports: import_ids.size, jobs: jobs }
    rescue => e
      Rails.logger.error("ghostnode cancel jobs: #{e.class}")
      raise
    end

    def purge_jobs(klass, ids, set)
      return 0 if ids.empty?

      removed = 0
      set.first(SCAN_LIMIT).each do |job|
        next unless job.klass == klass && ids.include?(job.args.first)

        job.delete
        removed += 1
      end
      removed
    end
  end
end
