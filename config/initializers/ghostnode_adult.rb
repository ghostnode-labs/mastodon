# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5b/R5c): wiring of the 18+ mounting points, all in one place so that few upstream lines change:
#   * Rack middleware: every request starts "closed" (marked posts hidden); ApplicationController opens it for a viewer behind the gate
#   * Status gets the mark (default scope, inheritance, counters, webhooks, search/FASP guards) by prepend
#   * trends ignore marked posts
#   * R5c: neutral mails / web push about marked posts, reports with marked posts (note to the website), media files of marked posts
require_relative '../../app/lib/ghostnode/adult_view'

Rails.application.config.middleware.use Ghostnode::AdultView::Middleware

Rails.application.config.to_prepare do
  Status.prepend(Ghostnode::AdultMark) unless Status <= Ghostnode::AdultMark
  [Trends::Tags, Trends::Links, Trends::Statuses].each do |klass|
    klass.prepend(Ghostnode::AdultTrends) unless klass <= Ghostnode::AdultTrends
  end
  NotificationMailer.prepend(Ghostnode::NeutralNotice::Mailer) unless NotificationMailer <= Ghostnode::NeutralNotice::Mailer
  Web::NotificationSerializer.prepend(Ghostnode::NeutralNotice::Push) unless Web::NotificationSerializer <= Ghostnode::NeutralNotice::Push
  Report.include(Ghostnode::AdultReports::Model) unless Report <= Ghostnode::AdultReports::Model
  # R5e: the mark follows later copies and files; two reading settings only behind the gate
  Quote.include(Ghostnode::AdultCopies::Quoting) unless Quote <= Ghostnode::AdultCopies::Quoting
  ActivityPub::FetchRemoteStatusService.prepend(Ghostnode::AdultCopies::Fetching) unless ActivityPub::FetchRemoteStatusService <= Ghostnode::AdultCopies::Fetching
  FetchRemoteStatusService.prepend(Ghostnode::AdultCopies::Resolving) unless FetchRemoteStatusService <= Ghostnode::AdultCopies::Resolving
  MediaAttachment.include(Ghostnode::AdultCopies::Files) unless MediaAttachment <= Ghostnode::AdultCopies::Files
  User.prepend(Ghostnode::ReadingSettings) unless User <= Ghostnode::ReadingSettings
  # R5e: the 30-day clean-up of hidden posts leaves out the ones that wait for a decision
  Scheduler::UserCleanupScheduler.prepend(Ghostnode::MinorHold::KeepHeld) unless Scheduler::UserCleanupScheduler <= Ghostnode::MinorHold::KeepHeld
end
