# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: signed calls "peer.report", "peer.release" and "peer.drop" of the website API (website -> GhostSocials, stage X4; see
# Ghostnode::SiteApi). Somebody reported a post on the website: it goes into the report queue here, with the server as reporter,
# so that the author cannot remove it for good before somebody has decided (a reported post is only hidden on deletion). Own code.
#
#   peer.report {id, hide, urgent}  local posts by number (also when the 18+ mark is gone meanwhile). hide: hidden for everybody
#                           at once (Ghostnode::MinorHold.hold!) with an urgent report. urgent without hide: urgent report, the post
#                           stays visible. Neither: an ordinary report. Answers what proves the post without copying it: SHA-256,
#                           type and size of every original file, the time of the post and the GhostID of the author.
#   peer.release {id}       the website decided "no violation": undoes a hiding that this call did. A post that GhostSocials hid
#                           itself stays hidden (released: false). Answers released, visible and, when not visible, reason
#                           (author, moderation, gone).
#   peer.drop {id}          removes a post for good that is held by such a report (files included) and closes the report. A post
#                           that was released here is never removed (released: true); a post that is gone says found: false.
# No content leaves in any answer; logs carry numbers only.
module Ghostnode
  module PeerReport
    ID_RE = /\A[1-9][0-9]{0,18}\z/
    # first words of the comment of a report from the website: it hid the post (only those can be released from there) / did not
    SITE_HELD = '[Webseite verborgen]'
    SITE_MARK = '[Webseite]'
    DROPPED_TTL = 60.days.to_i
    # who reported is forgotten after this time without a new report (and with the account)
    REPORTER_TTL = 400.days.to_i

    module_function

    def report(params)
      id = number(params)
      hide = params['hide']
      urgent = params.fetch('urgent', hide)
      raise Ghostnode::SiteEvents::BadRequest, 'bad_hide' unless [true, false].include?(hide) && [true, false].include?(urgent)

      status = find(id)
      return { 'found' => false } if status.nil?

      remember_reporters(status.id, params['by'])
      # only a suspected minor locks; the website says so itself, also when its day limit keeps it from hiding
      Ghostnode::MinorHold.mark!(status.id) if params.fetch('minor', hide) == true
      Ghostnode::AdultView.internal do
        proof = proof_of(status)
        if hide && !status.discarded?
          file_report(status, :held) # before hiding: the worker of hold! then finds this report and files no second one
          Ghostnode::MinorHold.hold!(status)
        else
          file_report(status, hide || urgent ? :urgent : :normal)
        end
        { 'found' => true }.merge(proof)
      end
    end

    # who reported it on the website (GhostIDs, server to server only): that person does not handle it here
    def remember_reporters(status_id, subs)
      Array(subs).first(50).grep(String).grep(Ghostnode::Gate::SUB_RE).each do |sub|
        RedisConnection.with do |redis|
          redis.sadd(Ghostnode::OwnCase.reporter_key(sub), status_id)
          redis.expire(Ghostnode::OwnCase.reporter_key(sub), REPORTER_TTL)
        end
      end
    end

    # released: nothing of the website hides it any more. visible: it really can be seen again; else reason says why not.
    def release(params)
      id = number(params)
      Ghostnode::MinorHold.free!(id) # the website decided: its lock ends, whatever still hides the post here
      status = find(id)
      return answer(true, 'gone') if status.nil?

      Ghostnode::AdultView.internal do
        next answer(true) unless status.discarded?

        held = Ghostnode::MinorHold.own_reports.unresolved.where('? = ANY (status_ids)', status.id).to_a
        # not hidden by a report of the server: deleted by the author (or removed by somebody here after the reports were closed)
        next answer(true, Report.where('? = ANY (status_ids)', status.id).resolved.exists? ? 'moderation' : 'author') if held.empty?
        next answer(false, 'moderation') if held.any? { |report| !report.comment.start_with?(SITE_MARK, SITE_HELD) }
        # reported while visible and deleted by the author afterwards
        next answer(true, 'author') if held.none? { |report| report.comment.start_with?(SITE_HELD) }
        next answer(false, 'moderation') if Ghostnode::MinorHold.hit?(status)

        Ghostnode::MinorHold.restore!(status, by: nil)
        answer(true)
      end
    end

    def answer(released, reason = nil)
      { 'released' => released, 'visible' => reason.nil?, 'reason' => reason }.compact
    end

    # the website noted that the authorities are told (on) or took that back
    def authority(params)
      id = number(params)
      on = params['on']
      raise Ghostnode::SiteEvents::BadRequest, 'bad_on' unless [true, false].include?(on)

      Ghostnode::MinorHold.authority!(id, on)
      Ghostnode::Audit.write(action: 'content.authority', target: "status:#{id}", sub: nil, meta: { 'on' => on }, level: 'security')
      {}
    end

    def drop(params)
      id = number(params)
      status = find(id)
      return gone(id) if status.nil?

      Ghostnode::AdultView.internal do
        reports = Ghostnode::MinorHold.own_reports.where('? = ANY (status_ids)', status.id)
        # visible again after a report of the server: somebody here released it
        next { 'dropped' => false, 'released' => true } if !status.discarded? && reports.resolved.exists? && !reports.unresolved.exists?
        # only what is held by a report of the server, never an ordinary post
        next { 'dropped' => false, 'found' => true } unless status.discarded? && reports.exists?

        Ghostnode::MinorHold.free!(status.id)
        RemoveStatusService.new.call(status, immediate: true)
        reports.unresolved.find_each { |report| report.resolve!(Account.representative) }
        RedisConnection.with { |redis| redis.set(dropped_key(id), '1', ex: DROPPED_TTL) }
        Ghostnode::Audit.write(action: 'content.drop', target: "status:#{id}", sub: nil, level: 'security')
        { 'dropped' => true }
      end
    end

    # not here any more: removed by this call before (the answer was lost) or by somebody else
    def gone(id)
      RedisConnection.with { |redis| redis.exists?(dropped_key(id)) } ? { 'dropped' => true } : { 'dropped' => false, 'found' => false }
    end

    def dropped_key(id)
      "ghostnode:peer:dropped:#{id}"
    end

    def number(params)
      id = params['id']
      raise Ghostnode::SiteEvents::BadRequest, 'bad_id' unless id.is_a?(String) && ID_RE.match?(id)

      id.to_i
    end

    def find(id)
      Status.unscoped.find_by(id: id, local: true)
    end

    def proof_of(status)
      {
        'at' => status.created_at.to_i,
        'sub' => Ghostnode::Gate.sub_for(status.account.user).to_s,
        'files' => status.media_attachments.filter_map { |media| file_proof(media) },
      }
    end

    def file_proof(media)
      path = media.file.present? ? media.file.path(:original).to_s : ''
      return nil unless File.file?(path)

      { 'sha256' => Digest::SHA256.file(path).hexdigest, 'type' => media.file_content_type.to_s[0, 60], 'size' => File.size(path) }
    end

    # A report of the server. Urgent ones have the category of Ghostnode::MinorHold's own reports, ordinary ones do not.
    def file_report(status, level)
      existing = Report.unresolved.where(account_id: Account.representative.id).where('? = ANY (status_ids)', status.id).first
      return raise_report(existing, level) if existing

      report = Report.create!(account: Account.representative, target_account: status.account, status_ids: [status.id],
                              category: level == :normal ? 'other' : 'legal', comment: comment_for(level))
      Ghostnode::OwnCase.recipients(status.account_id, [status.id]).each do |user|
        LocalNotificationWorker.perform_async(user.account_id, report.id, 'Report', 'admin.report')
        AdminMailer.with(recipient: user.account).new_report(report).deliver_later if level != :normal && user.allows_report_emails?
      end
      Ghostnode::MinorHold.tell_author(status, :held) if level == :held
    end

    # a later, more serious call never lowers a report
    def raise_report(report, level)
      return if level == :normal || (level == :urgent && report.category == 'legal')

      report.update!(category: 'legal', comment: comment_for(level))
      Ghostnode::AdultReportWorker.perform_async(report.id)
      Ghostnode::MinorHold.tell_author(report.statuses.first, :held) if level == :held && report.statuses.first
    end

    def comment_for(level)
      case level
      when :held then "#{SITE_HELD} #{I18n.t('ghostnode.held.report_comment')}"
      when :urgent then "#{SITE_MARK} #{I18n.t('ghostnode.held.urgent_comment')}"
      else "#{SITE_MARK} #{I18n.t('ghostnode.held.site_comment')}"
      end
    end
  end
end
