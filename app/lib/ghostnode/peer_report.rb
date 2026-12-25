# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: signed calls "peer.report" and "peer.drop" of the website API (website -> GhostSocials, stage X4; see
# Ghostnode::SiteApi). Somebody reported a post on the website: it goes into the report queue here, with the server as reporter,
# so that the author cannot remove it for good before somebody has decided (a reported post is only hidden on deletion). Own code.
#
#   peer.report {id, hide}  only local marked posts. hide: hidden for everybody at once (Ghostnode::MinorHold.hold!), else only
#                           reported. Answers what proves the post without copying it: SHA-256, type and size of every original
#                           file, the time of the post and the GhostID of the author.
#   peer.drop {id}          removes a post for good that was held by such a report (files included) and closes the report.
# No content leaves in either answer; logs carry numbers only.
module Ghostnode
  module PeerReport
    ID_RE = /\A[1-9][0-9]{0,18}\z/

    module_function

    def report(params)
      status = find(params)
      hide = params['hide']
      raise Ghostnode::SiteEvents::BadRequest, 'bad_hide' unless [true, false].include?(hide)
      return { 'found' => false } if status.nil?

      Ghostnode::AdultView.internal do
        proof = proof_of(status)
        if hide && !status.discarded?
          Ghostnode::MinorHold.hold!(status)
        else
          file_report(status)
        end
        { 'found' => true }.merge(proof)
      end
    end

    def drop(params)
      status = find(params)
      return { 'dropped' => true } if status.nil?

      Ghostnode::AdultView.internal do
        reports = Ghostnode::MinorHold.own_reports.where('? = ANY (status_ids)', status.id)
        # only what was held by a report of the server, never an ordinary post
        next { 'dropped' => false } unless status.discarded? && reports.exists?

        RemoveStatusService.new.call(status, immediate: true)
        reports.unresolved.find_each { |report| report.resolve!(Account.representative) }
        Ghostnode::Audit.write(action: 'content.drop', target: "status:#{status.id}", sub: nil, level: 'security')
        { 'dropped' => true }
      end
    end

    def find(params)
      id = params['id']
      raise Ghostnode::SiteEvents::BadRequest, 'bad_id' unless id.is_a?(String) && ID_RE.match?(id)

      Status.unscoped.find_by(id: id.to_i, local: true, adult_mark: true)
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

    # a report of the server, like MinorHold.report!, without hiding and without a notice to the author
    def file_report(status)
      return if Ghostnode::MinorHold.own_reports.unresolved.exists?(['? = ANY (status_ids)', status.id])

      report = Report.create!(account: Account.representative, target_account: status.account, status_ids: [status.id],
                              category: 'legal', comment: I18n.t('ghostnode.held.report_comment'))
      User.those_who_can(:manage_reports).includes(:account).find_each do |user|
        LocalNotificationWorker.perform_async(user.account_id, report.id, 'Report', 'admin.report')
      end
    end
  end
end
