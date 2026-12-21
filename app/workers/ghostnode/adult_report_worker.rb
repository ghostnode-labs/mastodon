# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5c): tells the website (signed, neutral: number of the report + number of marked posts, no content) that a
# report contains marked posts. Retried by Sidekiq while the website is unreachable; nothing is sent when no post is marked.
class Ghostnode::AdultReportWorker
  include Sidekiq::Worker

  sidekiq_options queue: 'default', retry: 10

  def perform(report_id)
    report = Report.find_by(id: report_id)
    return if report.nil?

    count = Ghostnode::AdultReports.marked_count(report)
    return if count.zero?
    return unless Ghostnode::SiteApi.configured?

    answer = Ghostnode::SiteApi.call('report.adult', { 'rid' => report.id, 'cnt' => count })
    raise Ghostnode::SiteApi::Error, 'site did not accept the report notice' unless answer['ok'] == true
  end
end
