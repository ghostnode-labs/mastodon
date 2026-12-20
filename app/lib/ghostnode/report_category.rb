# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5a): only the hook of the report category `ghostnode_unmarked_sensitive` ("not marked"). The category itself is
# the enum entry in Report (marked patch). Who may use it: a local reporter that passes the gate (Ghostnode::Gate.adult?) - for
# everybody else it does not exist (same error as any unknown category). The wording of the report form comes in stage R5b,
# behind the gate. Included into Report from config/initializers/ghostnode_gate.rb.
module Ghostnode
  module ReportCategory
    CATEGORY = 'ghostnode_unmarked_sensitive'

    extend ActiveSupport::Concern

    included do
      validate :ghostnode_category_behind_gate, if: -> { category_changed? && category == CATEGORY }
    end

    private

    def ghostnode_category_behind_gate
      errors.add(:category, :inclusion) unless account&.local? && Ghostnode::Gate.adult?(account)
    end
  end
end
