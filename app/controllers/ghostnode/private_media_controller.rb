# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5c): delivers the media files of marked posts, and only through the gate (Ghostnode::PrivateMedia.resolve):
# valid short-lived HMAC address + the viewer in the address passes the gate right now (fresh, fail closed). Everything else -
# wrong or expired signature, no gate, panic, website unreachable, unknown or unflagged attachment - is the same bare 404.
# The file itself is sent by the web server (X-Accel-Redirect to an internal location with the private root as alias); this
# controller never reads the file. R5d: the gate answer per viewer is kept for 15 s (Ghostnode::PrivateMedia.gate_open?, a panic still wins within 5 s). A plain ActionController::Base on purpose: no session, no cookies, no layout.
module Ghostnode
  class PrivateMediaController < ActionController::Base # rubocop:disable Rails/ApplicationController
    def show
      result = Ghostnode::PrivateMedia.resolve(params[:id], params[:which], params[:style], params[:exp], params[:viewer], params[:sig], cache_gate: true)
      return deny if result.nil?

      relative, content_type = result
      response.headers['X-Accel-Redirect'] = "#{Ghostnode::PrivateMedia.internal_prefix}/#{relative}"
      response.headers['Content-Type'] = content_type
      response.headers['Cache-Control'] = 'private, no-store'
      response.headers['X-Content-Type-Options'] = 'nosniff'
      response.headers['Content-Security-Policy'] = "default-src 'none'; sandbox"
      response.headers['Referrer-Policy'] = 'no-referrer'
      head 200
    rescue
      deny
    end

    private

    def deny
      response.headers['Cache-Control'] = 'no-store'
      head 404
    end
  end
end
