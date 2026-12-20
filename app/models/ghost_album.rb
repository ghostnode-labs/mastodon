# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: album of photo posts (stage R4). Own code; idea (albums / collections of photo posts) from Pixelfed v0.15.2
# (AGPL-3.0-only), see Ghostnode::Photos. Own table prefix ghost_.
#
# Rules:
#   * only posts of the owner, no boosts, no direct/limited posts;
#   * the album has a visibility of its own (public, unlisted, private) and never shows more than its posts allow
#     (a viewer sees a post in an album only when they may see the post itself);
#   * the public ActivityPub collection holds only posts that are public or unlisted, never a private one,
#     and only when the album itself is public or unlisted;
#   * marked posts (stage R5b, statuses.adult_mark) only for viewers behind the gate (Ghostnode::AdultView), never in the
#     collection for other servers, never as cover; an album with only marked posts does not exist for anybody else.
#
# == Schema Information
#
# Table name: ghost_albums
#
#  id          :bigint(8)        not null, primary key
#  account_id  :bigint(8)        not null
#  title       :string           default(""), not null
#  description :text             default(""), not null
#  visibility  :integer          default("public"), not null
#  position    :integer          default(0), not null
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#
class GhostAlbum < ApplicationRecord
  TITLE_MAX = 120
  DESCRIPTION_MAX = 1000
  MAX_ITEMS = 200
  MAX_PER_ACCOUNT = 50

  belongs_to :account

  has_many :items, -> { order(:position, :id) }, class_name: 'GhostAlbumItem', foreign_key: :album_id, inverse_of: :album, dependent: :delete_all

  enum :visibility, { public: 0, unlisted: 1, private: 2 }, suffix: :visibility, validate: true

  validates :title, presence: true, length: { maximum: TITLE_MAX }
  validates :description, length: { maximum: DESCRIPTION_MAX }
  validate :account_limit, on: :create

  scope :ordered, -> { order(:position, :id) }
  scope :federable, -> { where(visibility: %i(public unlisted)) }

  before_validation :normalize_text

  # Posts of this album in the saved order, visible to +viewer+ (nil = not signed in). Posts are removed from the list
  # when the viewer must not see them (StatusPolicy: private posts only for followers, blocks, direct posts).
  # All posts belong to the album owner, so the StatusPolicy answer for public/unlisted posts is the same for every post, and
  # "owner or follower" is the same for every private post; only mentions differ per private post. Computed once per call
  # (an album list would otherwise ask the database for every single post).
  def statuses_for(viewer)
    return [] unless visible_to?(viewer)

    shared = {}
    ordered_statuses(viewer).select do |status|
      if status.public_visibility? || status.unlisted_visibility?
        shared.fetch(:open) { shared[:open] = StatusPolicy.new(viewer, status).show? }
      elsif status.private_visibility?
        shared.fetch(:follower) { shared[:follower] = owner_or_follower?(viewer) } || StatusPolicy.new(viewer, status).show?
      else
        StatusPolicy.new(viewer, status).show?
      end
    end
  end

  # Posts for the public ActivityPub collection: only public/unlisted posts of an album that is public/unlisted itself.
  def federable_statuses
    return [] unless federable?

    ordered_statuses(nil, federation: true).select { |status| Ghostnode::Photos.federable?(status) }
  end

  # GhostNode (R5b): an album that holds only marked posts does not exist for other servers (not even as an empty collection)
  def federable?
    (public_visibility? || unlisted_visibility?) && !adult_only?
  end

  def visible_to?(viewer)
    return false if account.unavailable?
    return true if viewer && viewer.id == account_id
    return false if viewer && (account.blocking?(viewer) || (viewer.domain.present? && account.domain_blocking?(viewer.domain)))
    return false if adult_only? && !adult_viewer?(viewer) # R5b: looks like a missing album, no empty shell with a title
    return viewer.present? && viewer.following?(account) if private_visibility?

    true
  end

  # GhostNode (R5b): the album has posts and every one of them is marked (statuses.adult_mark; only an explicit false is unmarked)
  def adult_only?
    return @adult_only if defined?(@adult_only)

    ids = items.pluck(:status_id)
    @adult_only = ids.any? && Ghostnode::AdultView.internal { !Status.unscoped.exists?(id: ids, adult_mark: false) }
  end

  # Replaces the posts (ids in the wanted order). Foreign, unknown, boosted or direct posts are ignored.
  def replace_statuses!(status_ids)
    ids = Array(status_ids).map(&:to_i).uniq.take(MAX_ITEMS)
    allowed = account.statuses.where(id: ids, reblog_of_id: nil).where.not(visibility: [:direct, :limited]).pluck(:id)
    ids &= allowed
    ids = (ids + hidden_marked_item_ids).uniq.take(MAX_ITEMS) # R5b: posts the owner cannot see right now stay in the album

    transaction do
      items.where.not(status_id: ids).delete_all
      existing = items.reload.index_by(&:status_id)
      ids.each_with_index do |status_id, index|
        item = existing[status_id] || items.build(status_id: status_id)
        item.position = index
        item.save!
      end
    end
    remove_instance_variable(:@adult_only) if defined?(@adult_only)
    items.reload
  end

  def cover_status
    ordered_statuses(nil, federation: true).first
  end

  private

  # R5b: items whose post is marked while the reading check point hides marked posts in this request (the owner is not behind
  # the gate right now). They are kept at the end when the owner saves the album, never removed by a list the owner could not see.
  def hidden_marked_item_ids
    return [] unless Ghostnode::AdultView.hidden?

    current = items.pluck(:status_id)
    return [] if current.empty?

    Ghostnode::AdultView.internal { Status.unscoped.where(id: current, account_id: account_id).where.not(adult_mark: false).pluck(:id) }
  end

  def adult_viewer?(viewer)
    viewer.present? && Ghostnode::Gate.adult?(viewer)
  rescue
    false
  end

  def owner_or_follower?(viewer)
    viewer.present? && (viewer.id == account_id || viewer.following?(account))
  end

  # GhostNode (R5b): the one reading check point decides about marked posts: for a viewer Ghostnode::AdultView.filter (gate),
  # for other servers never (federation: true).
  def ordered_statuses(viewer = nil, federation: false)
    ids = items.pluck(:status_id)
    return [] if ids.empty?

    relation = Status.where(id: ids)
    relation = federation ? relation.where(adult_mark: false) : Ghostnode::AdultView.filter(relation, viewer)
    by_id = relation.includes(:account, :media_attachments).index_by(&:id)
    ids.filter_map { |id| by_id[id] }.select { |status| status.account_id == account_id && status.reblog_of_id.nil? }
  end

  def normalize_text
    self.title = title.to_s.gsub(/[[:cntrl:]]/, ' ').squish
    self.description = description.to_s.delete("\u0000").strip
  end

  def account_limit
    errors.add(:base, :too_many) if account && self.class.where(account_id: account_id).count >= MAX_PER_ACCOUNT
  end
end
