# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5b): wiring of the 18+ mounting points, all in one place so that few upstream lines change:
#   * Rack middleware: every request starts "closed" (marked posts hidden); ApplicationController opens it for a viewer behind the gate
#   * Status gets the mark (default scope, inheritance, counters, webhooks, search/FASP guards) by prepend
#   * trends ignore marked posts
require_relative '../../app/lib/ghostnode/adult_view'

Rails.application.config.middleware.use Ghostnode::AdultView::Middleware

Rails.application.config.to_prepare do
  Status.prepend(Ghostnode::AdultMark) unless Status <= Ghostnode::AdultMark
  [Trends::Tags, Trends::Links, Trends::Statuses].each do |klass|
    klass.prepend(Ghostnode::AdultTrends) unless klass <= Ghostnode::AdultTrends
  end
end
