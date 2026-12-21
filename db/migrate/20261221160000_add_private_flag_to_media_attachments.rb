# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5c): media_attachments.ghostnode_private = the files of this attachment lie in the private storage (outside
# public/) and are delivered only through the check point (Ghostnode::PrivateMedia). Additive, default false: nothing changes for
# existing rows. Set only for local attachments of marked posts.
class AddPrivateFlagToMediaAttachments < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_column :media_attachments, :ghostnode_private, :boolean, default: false, null: false
    add_index :media_attachments, :id, where: 'ghostnode_private', name: 'index_media_attachments_on_ghostnode_private', algorithm: :concurrently
  end
end
