# frozen_string_literal: true

# GhostNode fork: optional custom badge image (local custom emoji shortcode) for a role.
class AddGhostnodeBadgeShortcodeToUserRoles < ActiveRecord::Migration[8.1]
  def change
    add_column :user_roles, :ghostnode_badge_shortcode, :string
  end
end
