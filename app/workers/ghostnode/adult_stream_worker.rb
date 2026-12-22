# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode (stage R5e): a "delete" event for pages that are open right now. The personal stream is per person, so it goes only to
# connected people without the gate (everyone = true: to all, for posts that are hidden for everybody). Older posts are left to
# the next load of the page.
class Ghostnode::AdultStreamWorker
  include Sidekiq::Worker

  FRESH = 7.days
  KEY_RE = /\Asubscribed:timeline:(\d+)(:notifications)?\z/

  sidekiq_options queue: 'default', retry: 2

  def perform(status_id, everyone = false) # rubocop:disable Style/OptionalBooleanParameter -- Sidekiq job arguments are positional
    return if !everyone && Mastodon::Snowflake.to_time(status_id) < FRESH.ago

    message = JSON.generate(event: :delete, payload: status_id.to_s)
    subscribers.each do |account_id, channels|
      account = Account.local.find_by(id: account_id)
      next if account.nil? || (!everyone && Ghostnode::PrivateMedia.gate_open?(account, cache: true))

      RedisConnection.with { |redis| channels.each { |channel| redis.publish(channel, message) } }
    end
  end

  private

  def subscribers
    found = Hash.new { |hash, key| hash[key] = [] }
    RedisConnection.with do |redis|
      redis.scan_each(match: 'subscribed:timeline:*') do |key|
        match = KEY_RE.match(key)
        found[match[1].to_i] << key.delete_prefix('subscribed:') if match
      end
    end
    found
  end
end
