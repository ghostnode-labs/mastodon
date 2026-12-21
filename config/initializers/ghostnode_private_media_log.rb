# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5d): the signed address of a private media file (/gn/m/<id>/<kind>/<style>/<exp>/<viewer>/<sig>) holds the
# viewer's account number and a signature - it never belongs in a log. Two layers:
#   * Ghostnode::SilenceMediaRequest in front of Rails::Rack::Logger: no "Started GET ..." / processing lines for these paths
#     (the same mechanism Rails uses for the health check);
#   * lograge (production) ignores the controller action, so no request line is written either.
#   Own small middleware instead of Rails::Rack::SilenceRequest: it also works when Rails.logger is a plain ::Logger without
#   #silence (tootctl's progress helper swaps the logger for one), then it lowers the level to ERROR for the request itself.
module Ghostnode
  class SilenceMediaRequest
    PATH = %r{\A/gn/m/}

    def initialize(app)
      @app = app
    end

    def call(env)
      return @app.call(env) unless PATH.match?(env['PATH_INFO'].to_s)

      logger = Rails.logger
      return logger.silence(::Logger::ERROR) { @app.call(env) } if logger.respond_to?(:silence)

      level = logger.level
      begin
        logger.level = ::Logger::ERROR
        @app.call(env)
      ensure
        logger.level = level
      end
    end
  end
end
Rails.application.config.middleware.insert_before Rails::Rack::Logger, Ghostnode::SilenceMediaRequest
# lograge is loaded in production only
if Rails.application.config.respond_to?(:lograge)
  Rails.application.config.lograge.ignore_actions = Array(Rails.application.config.lograge.ignore_actions) + ['Ghostnode::PrivateMediaController#show']
end
