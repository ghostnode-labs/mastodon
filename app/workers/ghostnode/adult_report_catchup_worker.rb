# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5c): safety net for notices that Ghostnode::AdultReportWorker could not deliver (website away for longer than its
# retries, lost jobs, older website). Scheduler; sends the state again until the website confirmed it, and nothing after that:
#   * open reports of the server (from the database, so they are found even when Redis was emptied);
#   * every report whose last known state on the website is not the current one (resolved, removed, never confirmed);
#   * reports of the server that were resolved lately and never sent.
# The website recognises a repeated state, so this never causes a second notice there.
class Ghostnode::AdultReportCatchupWorker
  include Sidekiq::Worker

  PER_RUN = 50
  # the normal job has this long before the same report is looked at here
  GRACE = 5.minutes
  LATELY = 30.days

  sidekiq_options queue: 'scheduler', retry: 0, lock: :until_executed, lock_ttl: 30.minutes.to_i

  def perform
    return unless Ghostnode::SiteApi.configured?

    pending.first(PER_RUN).each { |id| break unless again?(id) }
  end

  private

  # -> false = the website is away or older: the rest would not arrive either
  def again?(id)
    Ghostnode::AdultReportWorker.new.perform(id) != false
  rescue Ghostnode::SiteApi::NotConfigured, Ghostnode::SiteApi::Unreachable, Ghostnode::SiteApi::Untrusted => e
    Rails.logger.warn("ghostnode reports: catch-up stopped (#{e.class})")
    false
  rescue => e
    Rails.logger.warn("ghostnode reports: catch-up skipped one (#{e.class})")
    !(e.is_a?(Ghostnode::SiteApi::Rejected) && e.code == 429)
  end

  # numbers of the reports to send, open reports of the server first
  def pending
    own = Ghostnode::MinorHold.own_reports
    known = RedisConnection.with { |redis| redis.hgetall(Ghostnode::AdultReportWorker::STATE_KEY) }.transform_keys(&:to_i)
    open_ids = Report.unresolved.where(id: known.keys).pluck(:id).to_set

    urgent = own.unresolved.order(:id).pluck(:id).reject { |id| known[id] == 'open' }
    differing = known.reject { |id, state| state == 'open' && open_ids.include?(id) }.keys.sort
    ids = (urgent + differing + unsent(own)).uniq
    ids - Report.where(id: ids, updated_at: GRACE.ago..).pluck(:id)
  end

  def unsent(own)
    ids = own.where(action_taken_at: LATELY.ago..).order(:id).pluck(:id)
    return [] if ids.empty?

    told = RedisConnection.with { |redis| redis.mget(ids.map { |id| Ghostnode::AdultReportWorker.told_key(id) }) }
    ids.zip(told).filter_map { |id, value| id if value.nil? }
  end
end
