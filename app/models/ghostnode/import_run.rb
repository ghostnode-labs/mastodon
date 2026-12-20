# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode (stage R6a): protocol of a real import run. Numbers and error codes only - no contents of posts, messages or names.
# == Schema Information
#
# Table name: ghost_import_runs
#
#  id          :bigint(8)        not null, primary key
#  source      :string           default("pixelfed"), not null
#  started_at  :datetime         not null
#  finished_at :datetime
#  counts      :jsonb            not null
#  error_codes :jsonb            not null
#
class Ghostnode::ImportRun < ApplicationRecord
  self.table_name = 'ghost_import_runs'
  MAX_ERRORS = 500
end
