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

# Mark every new web session with how it was created ('oidc' = GhostID sign-in, 'local' = password form). Ghostnode::Gate refuses
# local sessions except for the emergency accounts. Stored in the Rails session (encrypted and signed cookie), cleared on sign-out.
Warden::Manager.after_set_user except: :fetch do |_user, warden, opts|
  next unless opts[:scope] == :user

  warden.raw_session[Ghostnode::Gate::LOGIN_KEY] = Ghostnode::Gate.login_method_for(warden.env)
end
