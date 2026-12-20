# frozen_string_literal: true

# GhostNode fork (stage R6a): import from GhostPictures (Pixelfed). Additive only (own tables with the prefix ghost_), nothing of upstream is touched.
# ghost_import_map: which source row became which row here (makes the import repeatable and resumable, and says which posts are archive posts).
# ghost_import_runs: one line per real run, numbers and codes only, never contents of posts, messages or names.
class CreateGhostImportTables < ActiveRecord::Migration[8.1]
  def change
    create_table :ghost_import_map do |t|
      t.string :source, null: false, default: 'pixelfed'
      t.string :kind, null: false # profile, status, media, collection, message, follow
      t.bigint :src_id, null: false
      t.bigint :target_id, null: false
      t.string :label, null: false, default: '' # identifier only (profile: name of the old actor), never content
      t.datetime :created_at, null: false
    end
    add_index :ghost_import_map, [:source, :kind, :src_id], unique: true
    add_index :ghost_import_map, [:source, :kind, :target_id]

    create_table :ghost_import_runs do |t|
      t.string :source, null: false, default: 'pixelfed'
      t.datetime :started_at, null: false
      t.datetime :finished_at
      t.jsonb :counts, null: false, default: {}
      t.jsonb :error_codes, null: false, default: []
    end
  end
end
