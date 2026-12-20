# frozen_string_literal: true

# GhostNode fork (stage R4): albums of photo posts. Additive only (own tables with the prefix ghost_), nothing of upstream is touched.
# visibility uses the numbers of Status (0 public, 1 unlisted, 2 private); the album never shows more than its posts allow.
class CreateGhostAlbumTables < ActiveRecord::Migration[8.1]
  def change
    create_table :ghost_albums do |t|
      t.references :account, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :title, null: false, default: ''
      t.text :description, null: false, default: ''
      t.integer :visibility, null: false, default: 0
      t.integer :position, null: false, default: 0 # order of the albums on the profile
      t.timestamps
    end
    add_index :ghost_albums, [:account_id, :position, :id]

    create_table :ghost_album_items do |t|
      t.references :album, null: false, index: false, foreign_key: { to_table: :ghost_albums, on_delete: :cascade }
      t.references :status, null: false, index: true, foreign_key: { on_delete: :cascade }
      t.integer :position, null: false, default: 0 # order of the posts in the album
      t.datetime :created_at, null: false
    end
    add_index :ghost_album_items, [:album_id, :status_id], unique: true
    add_index :ghost_album_items, [:album_id, :position, :id]
  end
end
