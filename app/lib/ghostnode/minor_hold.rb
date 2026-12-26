# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5e): what happens to a post that crosses the hard limit (Ghostnode::MinorLimit).
#   * another server's post: the stored copy and its files are removed (remove_remote!), as if it had never been accepted;
#   * a local post is never destroyed automatically. It gets the existing state of a post removed by moderation while it is
#     reported (deleted_at = hidden for everybody, kept), plus the mark (never federated), and an urgent report in the existing
#     report queue (which tells the website through report.adult). Only people with report rights AND the gate release or delete it.
# The author gets a neutral mail (hidden while it is checked / visible again), without content. A held post is kept until somebody
# decides (Mastodon's own 30-day clean-up of hidden posts leaves it out, see KeepHeld).
# Logs and audit entries carry numbers only, never content. When a removed copy of another server had been reported, the report stays
# and gets a note with the address of the original (address only).
module Ghostnode
  module MinorHold
    class NotAllowed < Mastodon::NotPermittedError; end

    # Prepended to Scheduler::UserCleanupScheduler (config/initializers/ghostnode_adult.rb): the same loop as upstream
    # (app/workers/scheduler/user_cleanup_scheduler.rb @ v5.0.4, AGPL-3.0-or-later), only without the posts that wait for a decision.
    module KeepHeld
      private

      def clean_discarded_statuses!
        waiting = Ghostnode::MinorHold.held_ids | Ghostnode::MinorHold.site_ids
        Status.unscoped.discarded.where(deleted_at: ..self.class::DISCARDED_STATUSES_MAX_AGE_DAYS.days.ago).where.not(id: waiting).find_in_batches do |statuses|
          RemovalWorker.push_bulk(statuses) { |status| [status.id, { 'immediate' => true, 'skip_streaming' => true }] }
        end
      end
    end

    module_function

    # does this stored or about-to-be-stored post cross the limit?
    def hit?(status)
      return false if status.reblog_of_id.present?

      tags = status.text.to_s.scan(Tag::HASHTAG_RE).map { |match| Array(match).first }
      tags += status.tags.map(&:name) if status.persisted? && !status.local? # local: the text decides (during an edit the stored tags are the old ones)
      poll = status.preloadable_poll || (status.association(:poll).target if status.local?) # a new post has its poll only in memory
      warnings = [status.spoiler_text]
      adult = status.adult_mark? || Ghostnode::AdultSignals.match?(warnings: warnings, hashtags: tags, domain: status.account&.domain)
      Ghostnode::MinorLimit.hit?(
        hashtags: tags, warnings: warnings, adult: adult, sensitive: status.sensitive?,
        texts: [status.text, *status.media_attachments.map(&:description), *Array(poll&.options)], media: status.media_attachments.any?
      )
    end

    def remove_remote!(status)
      id = status.id
      keep_address(status)
      RemoveStatusService.new.call(status, immediate: true)
      stream_delete(id)
      record('content.remove', id)
    end

    # the reports that contain this post outlive it, with the address of the original (for a notice to the other server or the police)
    def keep_address(status)
      address = status.uri.to_s[0, 1_000]
      return if address.empty?

      Report.where('? = ANY (status_ids)', status.id).find_each do |report|
        report.notes.create!(account: Account.representative, content: I18n.with_locale(I18n.default_locale) { I18n.t('ghostnode.held.removed_note', address: address) })
      end
    end

    # a local post that is already stored (catch-up, changed picture description)
    def hold!(status)
      return if status.discarded?

      published = !status.adult_mark?
      status.update_columns(deleted_at: Time.now.utc, adult_mark: true, sensitive: true, updated_at: Time.now.utc)
      hide_files(status)
      if published
        count(status, :decrement_count!)
        Ghostnode::AdultMark.retract(status)
      end
      queue(status, marked: !published)
    end

    # hiding must not fail because of the files: without a private storage the worker still takes away their public permission
    def hide_files(status)
      Status.transaction(requires_new: true) { Ghostnode::PrivateMedia.sync_status(status) }
    rescue => e
      Rails.logger.warn("ghostnode limit: files of status=#{status.id} #{e.class}")
    end

    # the counters a marked post does not take part in
    def count(status, change)
      return if status.direct_visibility?

      change == :increment_count! ? status.account.increment_count!(:statuses_count, status_created_at: status.created_at) : status.account.decrement_count!(:statuses_count)
      status.thread&.public_send(change, :replies_count) if status.in_reply_to_id.present? && status.distributable?
    end

    # marked: did the post carry the 18+ mark before it was held? Needed for the release; if the note is lost, "yes" is assumed.
    def queue(status, marked:)
      RedisConnection.with { |redis| marked ? redis.del(unmarked_key(status.id)) : redis.set(unmarked_key(status.id), '1') }
      Ghostnode::MinorHoldWorker.perform_async(status.id)
    end

    def unmarked_key(status_id)
      "ghostnode:held:unmarked:#{status_id}"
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
      tell_author(status, :held)
      Ghostnode::OwnCase.recipients(status.account_id, [status.id]).each do |user|
        LocalNotificationWorker.perform_async(user.account_id, report.id, 'Report', 'admin.report')
        AdminMailer.with(recipient: user.account).new_report(report).deliver_later if user.allows_report_emails?
      end
    end

    # who may decide: report rights and the gate (fresh answer) - never about a post of their own (Ghostnode::OwnCase)
    def may_decide?(user, status = nil)
      !user.nil? && user.role.can?(:manage_reports) && Ghostnode::Gate.adult?(user.account) &&
        (status.nil? || !own_matter?(status, user))
    end

    # the own post, or one this person reported on the website
    def own_matter?(status, user)
      return true if Ghostnode::OwnCase.about?(status.account_id, user)

      Ghostnode::Gate.enabled? && !Ghostnode::OwnCase.exempt?(user) && Ghostnode::OwnCase.reported_by(user).include?(status.id)
    end

    # What the website marked (Ghostnode::PeerReport), kept apart from the reports: resolving a report, taking a post out of it
    # or limiting the account does not lift it. Only the website does ("peer.release", "peer.drop").
    MARKED = 'ghostnode:peer:marked'
    FREED = 'ghostnode:peer:freed'
    AUTHORITY = 'ghostnode:peer:authority' # the website has told the authorities: nobody releases or removes, without exception

    def mark!(status_id)
      RedisConnection.with do |redis|
        redis.sadd(MARKED, status_id)
        redis.srem(FREED, status_id)
      end
    end

    def free!(status_id)
      RedisConnection.with do |redis|
        redis.srem(MARKED, status_id)
        redis.sadd(FREED, status_id)
      end
    end

    def authority!(status_id, on)
      RedisConnection.with { |redis| on ? redis.sadd(AUTHORITY, status_id) : redis.srem(AUTHORITY, status_id) }
    end

    def authority_ids
      RedisConnection.with { |redis| redis.smembers(AUTHORITY) }.map(&:to_i)
    end

    # posts only the website decides about (open reports of the website count too, should the mark be missing)
    def site_ids
      marks = [Ghostnode::PeerReport::SITE_HELD, Ghostnode::PeerReport::SITE_MARK].map { |mark| "#{Report.sanitize_sql_like(mark)}%" }
      reported = own_reports.unresolved.where('comment LIKE ? OR comment LIKE ?', *marks).pluck(:status_ids).flatten
      marked, freed = RedisConnection.with { |redis| [redis.smembers(MARKED), redis.smembers(FREED)] }
      ((reported | marked.map(&:to_i)) - freed.map(&:to_i)) | authority_ids
    end

    # may this user not release or remove one of these posts? The owner and RootAdmins are exempt, except while the
    # authorities are involved.
    def locked?(status_ids, user)
      return false unless Ghostnode::Gate.enabled?

      ids = Array(status_ids).map(&:to_i)
      return true if ids.intersect?(authority_ids)

      !Ghostnode::OwnCase.exempt?(user) && ids.intersect?(site_ids)
    end

    # a neutral mail to the author: no content, only when the post was written
    def tell_author(status, kind)
      user = status.account.user
      return if user.nil? || user.disabled? || !user.confirmed? || !user.email_present?

      Ghostnode::PostNoticeMailer.with(user: user, written_at: status.created_at).public_send(kind).deliver_later
    end

    # the reports written by report! (nobody else can file one in the name of the server)
    def own_reports
      Report.where(account_id: Account.representative.id, category: 'legal')
    end

    # numbers of the posts that wait for a decision
    def held_ids
      waiting.where(id: own_reports.pluck(:status_ids).flatten.uniq).pluck(:id)
    end

    # held posts always carry the mark; a post its author deleted later has a resolved report (see close_reports)
    def waiting
      Status.unscoped.discarded.where(local: true, adult_mark: true)
    end

    # the decision ends the report of the server
    def close_reports(status_id, by)
      own_reports.unresolved.where('? = ANY (status_ids)', status_id).find_each { |report| report.resolve!(by&.account || Account.representative) }
    end

    # was this post reported by report! before? Visible now = it was released.
    def reported?(status_id)
      own_reports.exists?(['? = ANY (status_ids)', status_id])
    end

    # the posts of a report that wait for a decision (never a post its author deleted: such reports are not from report!)
    def held(report)
      return [] unless own_reports.exists?(id: report.id)

      Ghostnode::AdultView.internal { waiting.where(id: report.status_ids).to_a }
    end

    def release!(status, by:)
      raise NotAllowed unless may_decide?(by, status) && !locked?([status.id], by)

      restore!(status, by: by)
    end

    # the release itself, after whoever decides has been checked (by: nil = the decision came from the website, Ghostnode::PeerReport)
    def restore!(status, by:)
      Ghostnode::AdultView.internal do
        adult = !unmarked_before?(status) || Ghostnode::AdultSignals.match?(warnings: [status.spoiler_text], hashtags: status.tags.map(&:name))
        since = status.deleted_at
        Status.transaction do
          status.update_columns(deleted_at: nil, adult_mark: adult, updated_at: Time.now.utc)
          Status.unscoped.where(reblog_of_id: status.id, deleted_at: since..).update_all(deleted_at: nil, adult_mark: adult)
          Ghostnode::PrivateMedia.sync_status(status)
        end
        UpdateMediaAttachmentsPermissionsService.new.call(status.media_attachments, :public)
        count(status, :increment_count!) unless adult # a marked post is not counted
        DistributionWorker.perform_async(status.id) # timelines and notifications here (a new post was never delivered)
        ActivityPub::DistributionWorker.perform_async(status.id) unless adult
        LinkCrawlWorker.perform_async(status.id) unless adult
      end
      RedisConnection.with { |redis| redis.del(unmarked_key(status.id)) }
      close_reports(status.id, by)
      tell_author(status, :released)
      record('content.release', status.id, by)
    end

    # may the post come back without the mark? Not when it (or the post it quotes, answers or boosts) carries it.
    def unmarked_before?(status)
      RedisConnection.with { |redis| redis.exists?(unmarked_key(status.id)) } &&
        !Status.unscoped.exists?(id: [status.quote&.quoted_status_id, status.in_reply_to_id].compact, adult_mark: true)
    end

    def delete!(status, by:)
      raise NotAllowed unless may_decide?(by, status) && !locked?([status.id], by)

      Ghostnode::AdultView.internal { RemoveStatusService.new.call(status, immediate: true) }
      RedisConnection.with { |redis| redis.del(unmarked_key(status.id)) }
      close_reports(status.id, by)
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
