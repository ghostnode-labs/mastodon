# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: one post in an album (stage R4). Own code.
#
# == Schema Information
#
# Table name: ghost_album_items
#
#  id         :bigint(8)        not null, primary key
#  album_id   :bigint(8)        not null
#  status_id  :bigint(8)        not null
#  position   :integer          default(0), not null
#  created_at :datetime         not null
#
class GhostAlbumItem < ApplicationRecord
  belongs_to :album, class_name: 'GhostAlbum', inverse_of: :items
  belongs_to :status

  validates :status_id, uniqueness: { scope: :album_id }
  validate :status_of_owner

  private

  def status_of_owner
    return if album.nil? || status.nil?

    errors.add(:status_id, :invalid) if status.account_id != album.account_id || status.reblog_of_id.present? || status.direct_visibility? || status.limited_visibility?
    errors.add(:base, :too_many) if new_record? && album.items.count >= GhostAlbum::MAX_ITEMS
  end
end
