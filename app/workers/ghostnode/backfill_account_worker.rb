# frozen_string_literal: true

# GhostNode fork: see Ghostnode::Backfill
class Ghostnode::BackfillAccountWorker
  include Sidekiq::Worker

  sidekiq_options queue: 'pull', retry: 1, lock: :until_executed, lock_ttl: 1.day.to_i

  def perform(account_id)
    return unless Ghostnode::Backfill.enabled?

    Ghostnode::BackfillAccountService.new.call(Account.find(account_id))
  rescue ActiveRecord::RecordNotFound
    true
  end
end
