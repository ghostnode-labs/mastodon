# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5b): the per-post mark (statuses.adult_mark) on the Status model. PREPENDED to Status from
# config/initializers/ghostnode_adult.rb, so status.rb itself stays untouched (the private upstream callbacks are overridden here).
#   * reading: default scope through Ghostnode::AdultView (the one reading check point);
#   * writing: only a person behind the gate may set the mark (checked live, fail closed, NotAllowed = 403);
#   * a marked post is at least "sensitive"; boosts, replies and quotes of a marked post carry the mark (nothing of a marked post
#     reaches the general area through a copy of it);
#   * counters, trends, activity, webhooks and search do not see marked posts;
#   * marking an already federated post retracts it from the remote servers (Delete), unmarking publishes it normally.
module Ghostnode
  module AdultMark
    extend ActiveSupport::Concern

    # a person without the gate tried to mark (403 in the API)
    class NotAllowed < Mastodon::NotPermittedError; end

    prepended do
      default_scope { Ghostnode::AdultView.hidden? ? where(adult_mark: false) : all }

      # explicit form of the reading check point: Status.where(...).ghostnode_visible_to(viewer)
      scope :ghostnode_visible_to, ->(viewer) { Ghostnode::AdultView.filter(all, viewer) }

      before_validation :ghostnode_apply_mark
      before_save :ghostnode_hold_local, if: :ghostnode_hold_check? # R5e: the hard limit for local posts
      after_commit :ghostnode_finish_hold, on: [:create, :update], if: -> { @ghostnode_held } # R5e
      validate :ghostnode_mark_needs_gate, if: -> { local? && adult_mark_changed?(to: true) && !@ghostnode_inherited }
      after_save :ghostnode_sync_private_media, if: -> { local? || adult_mark? } # R5c / R5e (media of other servers): files of the attachments move to / from the private storage (every local save: re-used attachments of a deleted marked post, redraft)
      after_commit :ghostnode_after_mark_change, on: :update, if: -> { saved_change_to_adult_mark? }
    end

    class << self
      # the gate decision for writing (marking); the same check point as for reading. Raises NotAllowed.
      def require_gate!(account)
        raise NotAllowed unless Ghostnode::Gate.adult?(account)
      end

      # from controller params / API options: nil = not given
      def cast(value)
        return nil if value.nil? || value == ''

        ActiveModel::Type::Boolean.new.cast(value) ? true : false
      end

      # GHOSTNODE (R5e): marks a stored post by the system (signal of another server, quote of a marked post, sweep). No
      # validation, no edit, no delivery; the same follow-up as a mark set by the author. Never takes a mark away.
      def apply!(status)
        return if status.adult_mark?

        Status.transaction do
          status.update_columns(adult_mark: true, sensitive: true, updated_at: Time.now.utc)
          Ghostnode::PrivateMedia.sync_status(status)
        end
        status.send(:ghostnode_after_mark_change)
      end

      # Delete / Undo to the remote servers for a post that is being marked after it was published. Goes through the delivery
      # worker's one check point with the explicit retraction flag, which lets nothing but a Delete of a Tombstone / Undo through.
      def retract(status)
        return unless status.local?

        serializer = status.reblog? ? ActivityPub::UndoAnnounceSerializer : ActivityPub::DeleteNoteSerializer
        json = Retractor.new.json(status, serializer)
        inboxes = StatusReachFinder.new(status).inboxes
        ActivityPub::DeliveryWorker.push_bulk(inboxes, limit: 1_000) { |inbox_url| [json, status.account_id, inbox_url, { 'ghostnode_retract' => true }] }
      rescue => e
        Rails.logger.warn("ghostnode adult retract: #{e.class}")
      end
    end

    # serializes the Delete / Undo (signed) like RemoveStatusService does
    class Retractor
      include Payloadable

      def json(status, serializer)
        serialize_payload(status, serializer, signer: status.account, always_sign: true).to_json
      end
    end

    # a marked post shows no link preview (none is fetched, an existing one is not shown and is removed when the post is marked)
    def preview_card
      adult_mark? ? nil : super
    end

    # never in the search index (the index would answer people without the gate). PUBLIC like the upstream method
    # (Status::SearchConcern#searchable_by): the index importer and Chewy's delete_if call it from outside.
    def searchable_by
      adult_mark? ? [] : super
    end

    private

    # GHOSTNODE (R5e): a local post is checked when it is written or its words change (not on every other save, so that a
    # released post stays released)
    def ghostnode_hold_check?
      local? && deleted_at.nil? && reblog_of_id.nil? &&
        (new_record? || will_save_change_to_text? || will_save_change_to_spoiler_text? || will_save_change_to_ordered_media_attachment_ids?)
    end

    # hidden for everybody and marked in the same save: nothing ever distributes it. An edit is hidden right after the commit
    # instead (the edit history needs the post while it is written); the mark covers the time until then.
    def ghostnode_hold_local
      return unless Ghostnode::AdultView.internal { Ghostnode::MinorHold.hit?(self) }

      self.adult_mark = true
      self.sensitive = true
      self.deleted_at = Time.now.utc if new_record?
      @ghostnode_held = true
      @ghostnode_inherited = true
    end

    def ghostnode_finish_hold
      @ghostnode_held = false
      update_columns(deleted_at: Time.now.utc) if deleted_at.nil?
      Ghostnode::MinorHoldWorker.perform_async(id)
    end

    # a copy that is marked is not counted, not announced to webhooks and does not count as activity
    def increment_counter_caches
      super unless adult_mark?
    end

    def decrement_counter_caches
      super unless adult_mark?
    end

    def trigger_create_webhooks
      super unless adult_mark?
    end

    def trigger_update_webhooks
      super unless adult_mark?
    end

    def update_statistics
      super unless adult_mark?
    end

    # nothing about a marked post goes to the optional discovery providers (FASP)
    def announce_new_content_to_subscribed_fasp
      super unless adult_mark?
    end

    def announce_updated_content_to_subscribed_fasp
      super unless adult_mark?
    end

    def announce_deleted_content_to_subscribed_fasp
      super unless adult_mark?
    end

    def announce_trends_to_subscribed_fasp
      super unless adult_mark?
    end

    # R5c: inside the transaction of the save, so that a failing move rolls the mark back (422)
    def ghostnode_sync_private_media
      Ghostnode::PrivateMedia.sync_status(self)
    end

    # the mark of the copy follows the original (boost, quote), a reply to a marked post is marked; marked = at least sensitive
    def ghostnode_apply_mark
      # R5e: looked up unrestricted, a hidden original must still pass its mark on
      source = Ghostnode::AdultView.internal { [reblog, quote&.quoted_status, thread].compact.find(&:adult_mark) }
      if source && !adult_mark
        self.adult_mark = true
        @ghostnode_inherited = true
      end
      self.sensitive = true if adult_mark
    end

    # the optional discovery providers (FASP) got the address when the post was published: tell them it is gone (address only)
    def ghostnode_retract_from_fasp
      return unless Mastodon::Feature.fasp_enabled? && uri.present? && account_indexable? && public_visibility?

      Fasp::AnnounceContentLifecycleEventWorker.perform_async(uri, 'delete')
    end

    def ghostnode_mark_needs_gate
      errors.add(:adult_mark, :invalid) unless Ghostnode::Gate.adult?(account)
    end

    # after the flag changed (UpdateStatusService): counters, boosts, retraction / publication
    def ghostnode_after_mark_change
      Ghostnode::AdultView.internal do
        if adult_mark
          account&.decrement_count!(:statuses_count) unless direct_visibility?
          thread&.decrement_count!(:replies_count) if in_reply_to_id.present? && distributable?
          Ghostnode::AdultMark.retract(self)
          Ghostnode::AdultReports.status_marked(self)
          Ghostnode::AdultRepliesWorker.perform_async(id) # R5e: stored replies inherit the mark too
          Ghostnode::AdultStreamWorker.perform_async(id) # R5e: open pages of people without the gate drop it
          PreviewCardsStatus.where(status_id: id).delete_all
          ghostnode_retract_from_fasp
          reblogs.reorder(nil).find_each { |boost| boost.update_columns(adult_mark: true, sensitive: true) && Ghostnode::AdultMark.retract(boost) }
          Status.unscoped.where(id: Quote.where(quoted_status_id: id).select(:status_id), adult_mark: false).find_each { |quoting| Ghostnode::AdultMark.apply!(quoting) } # R5e
        else
          account&.increment_count!(:statuses_count, status_created_at: created_at) unless direct_visibility?
          thread&.increment_count!(:replies_count) if in_reply_to_id.present? && distributable?
          reblogs.reorder(nil).find_each { |boost| boost.update_columns(adult_mark: false) }
          ActivityPub::DistributionWorker.perform_async(id)
        end
      end
    rescue => e
      Rails.logger.warn("ghostnode adult mark change: #{e.class}")
    end
  end
end
