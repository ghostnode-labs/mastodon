# frozen_string_literal: true

# GhostNode fork (stage R7): which website club is published by which service account, and which club event by which post.
# Additive only (own tables with the prefix ghost_), nothing of upstream is touched.
class CreateGhostClubTables < ActiveRecord::Migration[8.1]
  def change
    create_table :ghost_club_accounts do |t|
      t.bigint :club_id, null: false # club id on the GhostNode website
      t.bigint :account_id, null: false
      t.string :slug, null: false, default: ''
      t.string :state, null: false, default: 'active' # active | removed (suspended by the sync) | removed_mod (left the website while a moderator had suspended it)
      t.string :fingerprint, null: false, default: ''
      t.timestamps
    end
    add_index :ghost_club_accounts, :club_id, unique: true
    add_index :ghost_club_accounts, :account_id, unique: true

    create_table :ghost_club_events do |t|
      t.bigint :club_id, null: false
      t.bigint :event_id, null: false # event id on the website
      t.bigint :status_id
      t.datetime :ends_at, null: false
      t.string :fingerprint, null: false, default: ''
      t.timestamps
    end
    add_index :ghost_club_events, [:club_id, :event_id], unique: true
  end
end
