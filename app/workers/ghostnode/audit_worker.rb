# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode: delivers one audit entry to the website (act audit.write). Any failure to deliver raises, so Sidekiq retries with
# its normal back-off (about 3 weeks); only an answer that says the entry itself is invalid (HTTP 400) is dropped.
class Ghostnode::AuditWorker
  include Sidekiq::Worker

  sidekiq_options queue: 'default', retry: 25

  def perform(payload)
    answer = Ghostnode::SiteApi.call('audit.write', payload.slice('sub', 'action', 'target', 'meta', 'level'))
    raise Ghostnode::SiteApi::Rejected.new('audit.write refused', 0) unless answer['ok'] == true

    true
  rescue Ghostnode::SiteApi::Rejected => e
    raise unless e.code == 400 # invalid entry: retrying cannot help

    Rails.logger.error('ghostnode audit: entry refused as invalid, dropped')
  end
end
