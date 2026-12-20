# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5a): additive tables only.
#   ghostnode_site_suspensions  accounts that were suspended because the website banned ('ban') or deleted ('delete') them: a lifted
#                               ban lifts only these (same suspended_at), and Mastodon's 30-day purge skips the 'ban' ones
#   ghostnode_adult_domains     remote servers of the separate server list (act like a suspension in the general area)
class CreateGhostnodeModerationTables < ActiveRecord::Migration[8.1]
  def change
    create_table :ghostnode_site_suspensions do |t|
      t.bigint :account_id, null: false
      t.string :mode, null: false, default: 'ban'
      t.datetime :suspended_at
      t.timestamps
    end
    add_index :ghostnode_site_suspensions, :account_id, unique: true

    create_table :ghostnode_adult_domains do |t|
      t.string :domain, null: false, default: ''
      t.bigint :created_by_account_id
      t.timestamps
    end
    add_index :ghostnode_adult_domains, :domain, unique: true
  end
end
