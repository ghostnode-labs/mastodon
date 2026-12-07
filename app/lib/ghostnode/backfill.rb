# frozen_string_literal: true

# GhostNode fork: opt-in backfill of a remote account's most recent public posts.
# Settings, throttling and the two triggers live here; the work is done by
# Ghostnode::BackfillAccountService in Ghostnode::BackfillAccountWorker.
module Ghostnode
  module Backfill
    extend Redisable
    extend DomainControlHelper

    LIMIT_RANGE = (10..100)
    DEFAULT_LIMIT = 40
    ACCOUNT_INTERVAL = 24.hours
    MAX_PER_HOUR = 20

    module_function

    def enabled?
      Setting.ghostnode_backfill_enabled == true
    end

    def limit
      value = Setting.ghostnode_backfill_limit.to_i
      LIMIT_RANGE.cover?(value) ? value : DEFAULT_LIMIT
    end

    def eligible?(account)
      account.present? && !account.local? && !account.suspended? && account.activitypub? &&
        account.outbox_url.present? && !domain_not_allowed?(account.domain)
    end

    # Trigger a: a local user follows a remote account.
    def enqueue(account)
      return false unless enabled? && eligible?(account) && claim_slot(account)

      Ghostnode::BackfillAccountWorker.perform_async(account.id)
      true
    end

    # Trigger b: first page of a remote account's statuses requested by a logged-in user.
    def enqueue_for_profile(account, user, params)
      return false if user.nil? || params[:max_id].present? || params[:min_id].present? || params[:since_id].present?
      return false unless enabled? && eligible?(account)
      return false if account.statuses.limit(limit).count >= limit

      enqueue(account)
    end

    # At most once per account per 24 h and MAX_PER_HOUR per server and hour.
    def claim_slot(account)
      key = "ghostnode:backfill:#{account.id}"
      return false unless with_redis { |redis| redis.set(key, '1', nx: true, ex: ACCOUNT_INTERVAL.to_i) }

      hourly_key = "ghostnode:backfill:hourly:#{Time.now.utc.strftime('%Y%m%d%H')}"
      count = with_redis do |redis|
        redis.incr(hourly_key).tap { |n| redis.expire(hourly_key, 1.hour.to_i) if n == 1 }
      end

      return true if count <= MAX_PER_HOUR

      with_redis { |redis| redis.del(key) }
      Rails.logger.info { "GhostNode backfill: hourly limit reached, skipping account #{account.id}" }
      false
    end
  end
end
