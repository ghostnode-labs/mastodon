# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5d): the signed address of a private media file (/gn/m/<id>/<kind>/<style>/<exp>/<viewer>/<sig>) holds the
# viewer's account number and a signature - it never belongs in a log. Two layers:
#   * Rails::Rack::SilenceRequest in front of Rails::Rack::Logger: no "Started GET ..." / processing lines for these paths
#     (the same mechanism Rails uses for the health check);
#   * lograge (production) ignores the controller action, so no request line is written either.
Rails.application.config.middleware.insert_before Rails::Rack::Logger, Rails::Rack::SilenceRequest, path: %r{\A/gn/m/}
# lograge is loaded in production only
if Rails.application.config.respond_to?(:lograge)
  Rails.application.config.lograge.ignore_actions = Array(Rails.application.config.lograge.ignore_actions) + ['Ghostnode::PrivateMediaController#show']
end
