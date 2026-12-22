# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5c): tells the website (signed, neutral: numbers only, no content) about a report with marked posts:
# number of the report, number of marked posts, `done` (1 = resolved, 0 = open) and `urg` (1 = the server filed the report itself
# to protect minors, Ghostnode::MinorHold). The state is read when the notice is sent, never taken from the job arguments, so
# retries cannot bring back an older state. Retried by Sidekiq while the website is unreachable. A report without marked posts is
# only sent when the server filed it or the website already knows it.
class Ghostnode::AdultReportWorker
  include Sidekiq::Worker

  sidekiq_options queue: 'default', retry: 10

  # how long the website keeps a report it has not heard about
  TOLD_TTL = 400.days.to_i

  def perform(report_id)
    report = Report.find_by(id: report_id)
    return if report.nil?

    urgent = Ghostnode::MinorHold.own_reports.exists?(id: report.id)
    count = Ghostnode::AdultReports.marked_count(report)
    return if count.zero? && !urgent && !told?(report.id)
    return unless Ghostnode::SiteApi.configured?

    done = report.action_taken?
    # only a resolved report may carry 0; a report of the server always counts at least 1
    count = 1 if count.zero? && (urgent || !done)
    deliver(report.id, count, done, urgent)

    # resolved or reopened while the notice was on its way: send the new state once more
    requeue = Report.where(id: report.id).pick(:action_taken_at).present? != done
    Ghostnode::AdultReportWorker.perform_async(report.id) if requeue
  end

  private

  def deliver(rid, count, done, urgent)
    payload = { 'rid' => rid, 'cnt' => count, 'done' => done ? 1 : 0 }
    payload['urg'] = 1 if urgent

    begin
      call_site(payload)
    rescue Ghostnode::SiteApi::Rejected => e
      raise unless e.message.include?('(bad_payload)')
      # an older website knows neither field (nor a count of 0): once more without them
      return if count.zero?

      call_site(payload.slice('rid', 'cnt'))
    end

    RedisConnection.with { |redis| redis.set(told_key(rid), '1', ex: TOLD_TTL) }
  end

  def call_site(payload)
    answer = Ghostnode::SiteApi.call('report.adult', payload)
    raise Ghostnode::SiteApi::Error, 'site did not accept the report notice' unless answer['ok'] == true
  end

  def told?(rid)
    RedisConnection.with { |redis| redis.exists?(told_key(rid)) }
  end

  def told_key(rid)
    "ghostnode:report:told:#{rid}"
  end
end
