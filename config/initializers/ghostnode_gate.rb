# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R1b): the receiver route of the website API and the audit hook. Own initializer so that no upstream file
# (config/routes.rb) has to change.

require_relative '../../app/lib/ghostnode/oidc_config'

# POST /siteapi - signed server-to-server calls from the GhostNode website (no CSRF, no session).
Rails.application.routes.prepend do
  post '/siteapi', to: 'ghostnode/site_api#create', as: :ghostnode_site_api, format: false

  # GhostID sign-in callback at the address registered on the website (OmniAuth callback_path is set in Ghostnode::OidcConfig)
  if ENV['GHOSTNODE_GATE'] == 'true'
    devise_scope :user do
      match Ghostnode::OidcConfig::CALLBACK_PATH, to: 'auth/omniauth_callbacks#openid_connect', via: [:get, :post], as: :ghostnode_oidc_callback, format: false
    end
  end
end

Rails.application.config.to_prepare do
  Admin::ActionLog.include(Ghostnode::AuditHook)
end
