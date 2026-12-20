# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5a): marks an account that was suspended because the website banned it (mode 'ban') or deleted it (mode 'delete').
#   * a lifted ban lifts only such a suspension, and only while the account still carries the same suspended_at (a later suspension
#     by a local moderator is never lifted, even when a stale mark is left over);
#   * 'ban' suspensions are never purged by Mastodon's 30-day clean-up (Ghostnode::PurgeGuard) - a temporary ban must not destroy
#     data; 'delete' suspensions are purged after the usual 30 days (Delete(Actor) is federated then).
module Ghostnode
  class SiteSuspension < ApplicationRecord
    self.table_name = 'ghostnode_site_suspensions'
    MODES = %w(ban delete).freeze

    validates :mode, inclusion: { in: MODES }

    scope :bans, -> { where(mode: 'ban') }

    class << self
      # remembers the suspension the website caused (account must already be suspended)
      def record!(account, mode)
        mark = find_or_initialize_by(account_id: account.id)
        mark.update!(mode: mode, suspended_at: account.suspended_at)
        mark
      rescue ActiveRecord::RecordNotUnique
        retry
      end

      def marked?(account)
        exists?(account_id: account.id)
      end

      # the mark still describes the current suspension of the account
      def current_for(account)
        mark = find_by(account_id: account.id)
        return nil if mark.nil? || !account.suspended? || mark.suspended_at.nil?
        return nil unless (mark.suspended_at.to_r - account.suspended_at.to_r).abs < Rational(1, 1000)

        mark
      end

      def clear!(account)
        where(account_id: account.id).delete_all
      end
    end
  end
end
