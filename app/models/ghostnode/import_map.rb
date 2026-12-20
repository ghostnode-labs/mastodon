# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode (stage R6a): "source row -> row here" of an import (Ghostnode::PixelfedImport). Own code.
# kind 'profile': src_id = Pixelfed profile id, target_id = Account id, label = name of the old actor (what the Move alias may point to).
# kind 'status' (archive post), 'message' (Pixelfed DM message id -> direct status; these are archive statuses too), 'dm_conversation' (-> Conversation),
# 'media', 'collection' (-> GhostAlbum), 'follow' (follower row id -> Follow).
# == Schema Information
#
# Table name: ghost_import_map
#
#  id         :bigint(8)        not null, primary key
#  source     :string           default("pixelfed"), not null
#  kind       :string           not null
#  src_id     :bigint(8)        not null
#  target_id  :bigint(8)        not null
#  label      :string           default(""), not null
#  created_at :datetime         not null
#
class Ghostnode::ImportMap < ApplicationRecord
  self.table_name = 'ghost_import_map'

  KINDS = %w(profile status media collection message follow dm_conversation).freeze

  validates :source, inclusion: { in: %w(pixelfed) }
  validates :kind, inclusion: { in: KINDS }
  validates :src_id, :target_id, presence: true
  validates :src_id, uniqueness: { scope: [:source, :kind] }

  scope :for_source, ->(source) { where(source: source) }

  # Ids of Status rows that came out of an import (archive posts): never delivered, never fanned out.
  def self.archive_status_ids(source = 'pixelfed')
    where(source: source, kind: %w(status message)).select(:target_id)
  end

  def self.archive_status?(status_id, source = 'pixelfed')
    exists?(source: source, kind: %w(status message), target_id: status_id)
  end
end
