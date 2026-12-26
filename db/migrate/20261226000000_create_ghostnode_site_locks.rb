# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: additive table only.
#   ghostnode_site_locks  posts only the website decides about (marked for a suspected minor, or the authorities are told); no foreign
#                         key, the mark has to outlive reports, limits and account deletion
class CreateGhostnodeSiteLocks < ActiveRecord::Migration[8.1]
  def change
    create_table :ghostnode_site_locks do |t|
      t.bigint :status_id, null: false
      t.boolean :minor, null: false, default: false
      t.boolean :authority, null: false, default: false
      t.timestamps
    end
    add_index :ghostnode_site_locks, :status_id, unique: true
  end
end
