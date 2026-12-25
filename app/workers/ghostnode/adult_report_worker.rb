# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5c): tells the website (signed, neutral: numbers only, no content) about a report with marked posts:
# number of the report, number of marked posts, `done` (1 = resolved, 0 = open) and `urg` (1 = the server filed the report itself
# to protect minors, Ghostnode::MinorHold). The state is read when the notice is sent, never taken from the job arguments, so
# retries cannot bring back an older state. Retried by Sidekiq while the website is unreachable; what is still not confirmed after
# that is sent by Ghostnode::AdultReportCatchupWorker. A report without marked posts is only sent when the server filed it or the
# website already knows it; a report that no longer exists is closed on the website when it was sent before.
class Ghostnode::AdultReportWorker
  include Sidekiq::Worker

  sidekiq_options queue: 'default', retry: 10

  # how long the website keeps a report it has not heard about
  TOLD_TTL = 400.days.to_i
  # number of the report => what the website was last told: 'sent' (not confirmed) or 'open' (confirmed); no entry once it confirmed
  # "resolved"
  STATE_KEY = 'ghostnode:report:state'

  def self.told_key(rid)
    "ghostnode:report:told:#{rid}"
  end

  # -> true = confirmed with the state, false = an older website that does not know the state, nil = nothing to send
  def perform(report_id)
    report = Report.find_by(id: report_id)
    return close_missing(report_id) if report.nil?

    urgent = Ghostnode::MinorHold.own_reports.exists?(id: report.id)
    count = Ghostnode::AdultReports.marked_count(report)
    return if count.zero? && !urgent && !told?(report.id)
    return unless Ghostnode::SiteApi.configured?

    done = report.action_taken?
    # only a resolved report may carry 0; a report of the server always counts at least 1
    count = 1 if count.zero? && (urgent || !done)
    confirmed = deliver(report.id, count, done, urgent, sub: reported_sub(report))

    # resolved or reopened while the notice was on its way: send the new state once more
    requeue = Report.where(id: report.id).pick(:action_taken_at).present? != done
    Ghostnode::AdultReportWorker.perform_async(report.id) if requeue
    confirmed
  end

  private

  # the GhostID of the reported person (local accounts only), so that the website can leave the entry out for exactly them;
  # it only ever goes server to server in the signed call
  def reported_sub(report)
    account = report.target_account
    account&.local? ? Ghostnode::Gate.sub_for(account.user) : nil
  end

  # removed together with an account: nobody can resolve it any more
  def close_missing(rid)
    return unless RedisConnection.with { |redis| redis.hexists(STATE_KEY, rid.to_s) } && Ghostnode::SiteApi.configured?

    deliver(rid, 0, true, false)
  end

  def deliver(rid, count, done, urgent, sub: nil)
    payload = { 'rid' => rid, 'cnt' => count, 'done' => done ? 1 : 0 }
    payload['urg'] = 1 if urgent
    payload['sub'] = sub if sub
    RedisConnection.with { |redis| redis.hset(STATE_KEY, rid.to_s, 'sent') }

    begin
      call_site_without_sub_if_old(payload)
    rescue Ghostnode::SiteApi::Rejected => e
      raise unless e.message.include?('(bad_payload)')

      # an older website knows neither field (nor a count of 0): once more without them; the state stays "not confirmed"
      unless count.zero?
        call_site(payload.slice('rid', 'cnt'))
        remember(rid)
      end
      return false
    end

    remember(rid)
    RedisConnection.with { |redis| done ? redis.hdel(STATE_KEY, rid.to_s) : redis.hset(STATE_KEY, rid.to_s, 'open') }
    true
  end

  # a website that does not know the GhostID field yet: the same notice without it
  def call_site_without_sub_if_old(payload)
    call_site(payload)
  rescue Ghostnode::SiteApi::Rejected => e
    raise unless payload.key?('sub') && e.message.include?('(bad_payload)')

    call_site(payload.except('sub'))
  end

  def call_site(payload)
    answer = Ghostnode::SiteApi.call('report.adult', payload)
    raise Ghostnode::SiteApi::Error, 'site did not accept the report notice' unless answer['ok'] == true
  end

  def remember(rid)
    RedisConnection.with { |redis| redis.set(self.class.told_key(rid), '1', ex: TOLD_TTL) }
  end

  def told?(rid)
    RedisConnection.with { |redis| redis.exists?(self.class.told_key(rid)) || redis.hexists(STATE_KEY, rid.to_s) }
  end
end
