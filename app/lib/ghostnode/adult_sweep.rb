# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5e): catches up on stored posts, in small portions, ascending by id:
#   * the hard limit (Ghostnode::MinorLimit): copies of other servers are removed with their files, local posts are held
#     (Ghostnode::MinorHold: hidden and reported, never destroyed here);
#   * posts of other servers: the same signals as for new posts (Ghostnode::AdultSignals).
# The position is kept in Redis, so a restart goes on where it stopped; losing it only repeats harmless work. Run by the scheduler
# (Ghostnode::AdultSweepWorker), so it starts by itself after a deploy.
module Ghostnode
  module AdultSweep
    BATCH = 500
    VERSION = 2 # raise when the signals change: everything is checked again
    KEY = "ghostnode:adult_sweep:v#{VERSION}".freeze
    RETRY_KEY = "#{KEY}:retry".freeze # posts that could not be handled: tried again with every portion, so none is passed over

    module_function

    # checks the next portion; returns the number of posts looked at (0 = up to date)
    def step(limit: BATCH)
      Ghostnode::AdultView.internal do
        retry_failed(limit)
        batch = Status.unscoped.where(id: (position + 1)..)
          .reorder(id: :asc).limit(limit).preload(:account, :tags, :media_attachments, :preloadable_poll).to_a
        batch.each { |status| check(status) }
        RedisConnection.with { |redis| redis.set(KEY, batch.last.id) } if batch.any?
        batch.size
      end
    end

    def retry_failed(limit)
      ids = RedisConnection.with { |redis| redis.smembers(RETRY_KEY) }.first(limit)
      return if ids.empty?

      RedisConnection.with { |redis| redis.srem(RETRY_KEY, ids) }
      Status.unscoped.where(id: ids).preload(:account, :tags).to_a.each { |status| check(status) }
    end

    def position
      RedisConnection.with { |redis| redis.get(KEY).to_i }
    end

    def restart
      RedisConnection.with { |redis| redis.del(KEY) }
    end

    def check(status)
      return check_local(status) if status.local?

      if Ghostnode::MinorHold.hit?(status)
        Ghostnode::MinorHold.remove_remote!(status)
      elsif status.adult_mark?
        Ghostnode::PrivateMedia.sync_status(status) # media cached before this stage still lie in the public storage
      elsif signals?(status)
        Ghostnode::AdultMark.apply!(status)
      end
    rescue => e
      Rails.logger.warn("ghostnode sweep: status=#{status.id} #{e.class}")
      RedisConnection.with { |redis| redis.sadd(RETRY_KEY, status.id) }
    end

    def check_local(status)
      return if status.deleted_at.present?

      if Ghostnode::MinorHold.hit?(status) && !Ghostnode::MinorHold.reported?(status.id) # reported and visible = released
        Ghostnode::MinorHold.hold!(status)
      elsif status.adult_mark?
        Ghostnode::PrivateMedia.sync_status(status)
      end
    end

    def signals?(status)
      Ghostnode::AdultSignals.match?(warnings: [status.spoiler_text], hashtags: status.tags.map(&:name), domain: status.account&.domain) ||
        Status.unscoped.exists?(id: [status.reblog_of_id, status.quote&.quoted_status_id, status.in_reply_to_id].compact, adult_mark: true)
    end
  end
end
