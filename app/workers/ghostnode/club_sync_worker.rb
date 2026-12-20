# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode (stage R7): fetches the current state of one website club (act club.list / club.events) and updates its service account
# and event posts. Started by the website's club.sync. Transport problems raise, so Sidekiq retries; nothing is ever removed on an error.
class Ghostnode::ClubSyncWorker
  include Sidekiq::Worker

  sidekiq_options queue: 'default', retry: 8

  def perform(club_id)
    Ghostnode::Clubs.sync(club_id.to_i)
  rescue Ghostnode::SiteApi::NotConfigured
    Rails.logger.warn('ghostnode clubs: site API not configured, sync skipped')
  end
end
