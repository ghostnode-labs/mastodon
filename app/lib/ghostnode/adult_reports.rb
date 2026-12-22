# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5c): reports that contain marked posts.
#   * the website is told, neutral and signed (Ghostnode::SiteApi act `report.adult`, only the report number and the number of
#     marked posts, open or resolved, and whether the server filed it itself - never content); the website shows it only to people with the right `adult.moderate` and their own Verified 18+;
#   * in the Mastodon admin a moderator without the gate sees neither the marked posts nor their number (Report#ghostnode_status_ids)
#     but a plain note that the report is handled on the website; the category shows as "other" (Ghostnode::ReportCategory).
# Included into Report from config/initializers/ghostnode_adult.rb.
module Ghostnode
  module AdultReports
    module_function

    # number of marked posts among the reported ones (the real rows)
    def marked_count(report)
      ids = Array(report.status_ids)
      ids.empty? ? 0 : Status.unscoped.where(id: ids, adult_mark: true).count
    end

    # a post was marked: the reports that contain it are announced (again)
    def status_marked(status)
      Report.where('? = ANY (status_ids)', status.id).pluck(:id).each { |id| Ghostnode::AdultReportWorker.perform_async(id) }
    end

    # ids of the reported posts the viewer may know: all of them behind the gate, otherwise the unmarked ones
    def visible_status_ids(report)
      ids = Array(report.status_ids)
      return ids if ids.empty? || !Ghostnode::AdultView.hidden?

      Status.with_discarded.where(id: ids).pluck(:id)
    end

    # the viewer lacks the gate and the report holds marked posts: show the neutral note
    def elsewhere?(report)
      Ghostnode::AdultView.hidden? && marked_count(report).positive?
    end

    # included into Report
    module Model
      extend ActiveSupport::Concern

      included do
        after_commit :ghostnode_notify_site, on: :create
        # resolved or reopened, by whatever way (every one of them saves the record): tell the website the new state
        after_commit :ghostnode_notify_state, on: :update, if: :saved_change_to_action_taken_at?
      end

      def ghostnode_status_ids
        Ghostnode::AdultReports.visible_status_ids(self)
      end

      def ghostnode_elsewhere?
        Ghostnode::AdultReports.elsewhere?(self)
      end

      private

      def ghostnode_notify_site
        Ghostnode::AdultReportWorker.perform_async(id) if status_ids.present?
      end

      def ghostnode_notify_state
        Ghostnode::AdultReportWorker.perform_async(id) if status_ids.present?
      end
    end
  end
end
