# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode fork (stage R5b): per-post mark "18+ content". Additive: one boolean column (default false, never null) and a small
# index on the marked rows only. Existing rows stay unmarked; nothing is deleted or rewritten.
class AddAdultMarkToStatuses < ActiveRecord::Migration[8.1]
  def change
    add_column :statuses, :adult_mark, :boolean, default: false, null: false
    add_index :statuses, :id, where: 'adult_mark', name: 'index_statuses_on_adult_mark_marked', algorithm: :concurrently
  end

  disable_ddl_transaction!
end
