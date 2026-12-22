# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5e): the mark follows copies that are linked after they were saved. Quoting and Files are included into Quote and MediaAttachment from
# config/initializers/ghostnode_adult.rb.
module Ghostnode
  module AdultCopies
    # Storing a post of another server can happen inside a web request (search by address). It is a system step and needs the real
    # rows: otherwise a stored marked post looks unknown and would be stored a second time. Who may see the result is still decided
    # by StatusPolicy and the reading check point. Prepended to ActivityPub::FetchRemoteStatusService.
    module Fetching
      def call(...)
        Ghostnode::AdultView.internal { super }
      end
    end

    # The lookup by address answers "nothing found" for a hidden post instead of "not allowed" (which would say that it exists).
    # Prepended to FetchRemoteStatusService (used by ResolveURLService).
    module Resolving
      def call(...)
        status = super
        status&.adult_mark? && Ghostnode::AdultView.hidden? ? nil : status
      end
    end

    # a quote of another server is verified after the post was stored: quoted_status is set later
    module Quoting
      extend ActiveSupport::Concern

      included do
        after_commit :ghostnode_follow_mark, on: [:create, :update], if: -> { saved_change_to_quoted_status_id? }
      end

      private

      def ghostnode_follow_mark
        Ghostnode::AdultView.internal do
          next unless Status.unscoped.exists?(id: quoted_status_id, adult_mark: true)

          quoting = Status.unscoped.find_by(id: status_id, adult_mark: false)
          Ghostnode::AdultMark.apply!(quoting, own: quoting.account_id == quoted_account_id) if quoting
        end
      end
    end

    # A file must never be written into the public storage for a marked post. An object in memory may not know yet that the
    # attachment was flagged (edit of a remote post: the download comes after the save), so the database decides.
    module Files
      extend ActiveSupport::Concern

      included do
        before_save :ghostnode_keep_private, unless: :new_record?
        after_commit :ghostnode_check_description, on: :update, if: -> { saved_change_to_description? && status_id.present? }
      end

      private

      # the hard limit also for a picture description that is changed alone
      def ghostnode_check_description
        Ghostnode::AdultView.internal do
          status = Status.unscoped.find_by(id: status_id, deleted_at: nil)
          next unless status&.local? && Ghostnode::MinorHold.hit?(status)

          Ghostnode::MinorHold.hold!(status)
        end
      end

      def ghostnode_keep_private
        return if ghostnode_private?

        stored = MediaAttachment.where(id: id).pick(:ghostnode_private)
        empty = attribute_in_database(:file_file_name).blank? && attribute_in_database(:thumbnail_file_name).blank?
        return unless stored || (empty && Ghostnode::PrivateMedia.marked_status?(self))

        self.ghostnode_private = true
        clear_attribute_changes([:ghostnode_private]) if stored
      end
    end
  end
end
