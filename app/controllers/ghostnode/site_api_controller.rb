# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode: POST /siteapi, the receiver of the signed website API (stage R1b). No session, no cookies, no CSRF token
# (ActionController::API); authentication is the signature over the raw body, see Ghostnode::SiteApi.receive.
class Ghostnode::SiteApiController < ActionController::API
  def create
    raw = request.body.read(Ghostnode::SiteApi::MAX_BODY + 1).to_s
    code, body, kid, sig = Ghostnode::SiteApi.receive(raw, request.headers['X-GN-Sig'].to_s, request.headers['X-GN-Kid'].to_s)
    response.set_header('Cache-Control', 'no-store')
    if kid
      response.set_header('X-GN-Kid', kid)
      response.set_header('X-GN-Sig', sig)
    end
    render json: body, status: code
  end
end
