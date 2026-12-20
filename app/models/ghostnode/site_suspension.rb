# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5a): marks an account that was suspended because the website banned it (or deleted it). A lifted ban lifts
# only such suspensions, never one a local moderator made.
module Ghostnode
  class SiteSuspension < ApplicationRecord
    self.table_name = 'ghostnode_site_suspensions'

    class << self
      def mark!(account)
        create_or_find_by!(account_id: account.id)
      end

      def marked?(account)
        exists?(account_id: account.id)
      end

      def clear!(account)
        where(account_id: account.id).delete_all
      end
    end
  end
end
