# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

module Ghostnode
  # Included into Admin::ActionLog (config/initializers/ghostnode_gate.rb): every moderation/admin log entry goes to the website audit.
  module AuditHook
    extend ActiveSupport::Concern

    included do
      after_create_commit { Ghostnode::Audit.from_action_log(self) }
    end
  end
end
