# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode: see Ghostnode::MinorHold.locked? and db/migrate/20261226000000_create_ghostnode_site_locks.rb
class Ghostnode::SiteLock < ApplicationRecord
  self.table_name = 'ghostnode_site_locks'

  validates :status_id, presence: true

  def self.note!(status_id, **flags)
    find_or_create_by!(status_id: status_id).update!(flags)
  rescue ActiveRecord::RecordNotUnique
    retry
  end
end
