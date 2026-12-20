# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode (stage R7): safety net for missed club.sync messages - compares all published clubs with the website (scheduler).
class Ghostnode::ClubReconcileWorker
  include Sidekiq::Worker

  sidekiq_options queue: 'scheduler', retry: 0, lock: :until_executed, lock_ttl: 1.hour.to_i

  def perform
    Ghostnode::Clubs.reconcile_all
  rescue Ghostnode::SiteApi::NotConfigured, Ghostnode::SiteApi::Unreachable => e
    Rails.logger.warn("ghostnode clubs: reconcile skipped (#{e.class})")
  end
end
