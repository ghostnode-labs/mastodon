# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5e): what happens to a post that crosses the hard limit (Ghostnode::MinorLimit).
#   * another server's post: the stored copy and its files are removed (remove_remote!), as if it had never been accepted;
#   * a local post is never destroyed automatically. It gets the existing state of a post removed by moderation while it is
#     reported (deleted_at = hidden for everybody, kept), plus the mark (never federated), and an urgent report in the existing
#     report queue (which tells the website through report.adult). Only people with report rights AND the gate release or delete it.
# Logs and audit entries carry numbers only, never content.
module Ghostnode
  module MinorHold
    class NotAllowed < Mastodon::NotPermittedError; end

    module_function

    # does this stored or about-to-be-stored post cross the limit?
    def hit?(status)
      return false if status.reblog_of_id.present?

      tags = status.text.to_s.scan(Tag::HASHTAG_RE).map { |match| Array(match).first }
      tags += status.tags.map(&:name) if status.persisted?
      warnings = [status.spoiler_text]
      adult = status.adult_mark? || Ghostnode::AdultSignals.match?(warnings: warnings, hashtags: tags, domain: status.account&.domain)
      Ghostnode::MinorLimit.hit?(
        hashtags: tags, warnings: warnings, adult: adult, sensitive: status.sensitive?,
        texts: [status.text, *status.media_attachments.map(&:description), *Array(status.preloadable_poll&.options)]
      )
    end

    def remove_remote!(status)
      id = status.id
      RemoveStatusService.new.call(status, immediate: true)
      stream_delete(id)
      record('content.remove', id)
    end

    # a local post that is already stored (catch-up, changed picture description)
    def hold!(status)
      return if status.discarded?

      published = !status.adult_mark?
      Status.transaction do
        status.update_columns(deleted_at: Time.now.utc, adult_mark: true, sensitive: true, updated_at: Time.now.utc)
        Ghostnode::PrivateMedia.sync_status(status)
      end
      if published
        status.account.decrement_count!(:statuses_count) unless status.direct_visibility?
        Ghostnode::AdultMark.retract(status)
      end
      Ghostnode::MinorHoldWorker.perform_async(status.id)
    end

    # the rest of hiding (feeds, boosts, file permissions, open pages) and the report; run by the worker, safe to repeat
    def finish(status_id)
      status = Status.unscoped.find_by(id: status_id)
      return if status.nil? || status.deleted_at.nil?

      Ghostnode::AdultView.internal do
        RemoveStatusService.new.call(status, preserve: true)
        report!(status)
      end
      stream_delete(status.id)
      record('content.hold', status.id)
    end

    def report!(status)
      return if Report.unresolved.where('? = ANY (status_ids)', status.id).exists?(account_id: Account.representative.id)

      report = Report.create!(
        account: Account.representative, target_account: status.account, status_ids: [status.id], category: 'legal',
        comment: I18n.t('ghostnode.held.report_comment')
      )
      User.those_who_can(:manage_reports).includes(:account).find_each do |user|
        LocalNotificationWorker.perform_async(user.account_id, report.id, 'Report', 'admin.report')
        AdminMailer.with(recipient: user.account).new_report(report).deliver_later if user.allows_report_emails?
      end
    end

    # who may decide: report rights and the gate (fresh answer)
    def may_decide?(user)
      !user.nil? && user.role.can?(:manage_reports) && Ghostnode::Gate.adult?(user.account)
    end

    # the reported posts of a report that wait for a decision
    def held(report)
      Ghostnode::AdultView.internal do
        Status.unscoped.where(id: report.status_ids, local: true).where.not(deleted_at: nil).select { |status| hit?(status) }
      end
    end

    def release!(status, by:)
      raise NotAllowed unless may_decide?(by)

      Ghostnode::AdultView.internal do
        adult = Ghostnode::AdultSignals.match?(warnings: [status.spoiler_text], hashtags: status.tags.map(&:name))
        since = status.deleted_at
        Status.transaction do
          status.update_columns(deleted_at: nil, adult_mark: adult, updated_at: Time.now.utc)
          Status.unscoped.where(reblog_of_id: status.id, deleted_at: since..).update_all(deleted_at: nil, adult_mark: adult)
          Ghostnode::PrivateMedia.sync_status(status)
        end
        UpdateMediaAttachmentsPermissionsService.new.call(status.media_attachments, :public)
        status.account.increment_count!(:statuses_count) unless status.direct_visibility?
        ActivityPub::DistributionWorker.perform_async(status.id) unless adult
      end
      record('content.release', status.id, by)
    end

    def delete!(status, by:)
      raise NotAllowed unless may_decide?(by)

      Ghostnode::AdultView.internal { RemoveStatusService.new.call(status, immediate: true) }
      record('content.delete', status.id, by)
    end

    # open pages drop the post: everybody who is connected (the delete event carries only the number)
    def stream_delete(status_id)
      Ghostnode::AdultStreamWorker.perform_async(status_id, true)
    end

    def record(action, status_id, by = nil)
      Rails.logger.warn("ghostnode limit: #{action} status=#{status_id}")
      Ghostnode::Audit.write(action: action, target: "status:#{status_id}", sub: Ghostnode::Gate.sub_for(by), level: 'security')
    end
  end
end
