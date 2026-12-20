# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5b): marked posts do not count for trends (tags, links, posts) - a trend must not betray that marked content
# exists. Prepended to Trends::Tags / Trends::Links / Trends::Statuses from config/initializers/ghostnode_adult.rb.
module Ghostnode
  module AdultTrends
    def register(status, *args)
      return if status.adult_mark? || status.proper&.adult_mark?

      super
    end
  end
end
