# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R1b): the receiver route of the website API and the audit hook. Own initializer so that no upstream file
# (config/routes.rb) has to change.

require_relative '../../app/lib/ghostnode/oidc_config'

# lists of GhostIDs in signed website calls do not belong in the request log
Rails.application.config.filter_parameters += [/\A(subs|viewer)\z/]

# POST /siteapi - signed server-to-server calls from the GhostNode website (no CSRF, no session).
Rails.application.routes.prepend do
  post '/siteapi', to: 'ghostnode/site_api#create', as: :ghostnode_site_api, format: false

  # separate server list (stage R5a): the page is only rendered behind the gate (404 otherwise), adding by host needs federation.moderate
  get '/admin/server_stages', to: 'ghostnode/server_stages#index', as: :ghostnode_server_stages, format: false
  post '/admin/server_stages', to: 'ghostnode/server_stages#create', format: false
  post '/admin/held_posts/:id/release', to: 'ghostnode/held_posts#release', as: :ghostnode_held_release, format: false
  delete '/admin/held_posts/:id', to: 'ghostnode/held_posts#destroy', as: :ghostnode_held_post, format: false
  delete '/admin/server_stages/:id', to: 'ghostnode/server_stages#destroy', as: :ghostnode_server_stage, format: false

  # GhostID sign-in callback at the address registered on the website (OmniAuth callback_path is set in Ghostnode::OidcConfig)
  if ENV['GHOSTNODE_GATE'] == 'true'
    devise_scope :user do
      match Ghostnode::OidcConfig::CALLBACK_PATH, to: 'auth/omniauth_callbacks#openid_connect', via: [:get, :post], as: :ghostnode_oidc_callback, format: false
    end
  end
end

Rails.application.config.to_prepare do
  Admin::ActionLog.include(Ghostnode::AuditHook)

  # stage R5a: rights from the website (role guards), separate server list (acts like a suspension), report category hook
  User.include(Ghostnode::RoleGuard::UserModel)
  UserRole.include(Ghostnode::RoleGuard::RoleModel)
  Admin::RolesController.include(Ghostnode::RoleGuard::RolesController)
  Admin::Users::RolesController.include(Ghostnode::RoleGuard::UserRolesController)
  Report.include(Ghostnode::ReportCategory)
  DomainBlock.singleton_class.prepend(Ghostnode::DomainRule) unless DomainBlock.singleton_class.ancestors.include?(Ghostnode::DomainRule)
  # a website ban suspends without the 30-day purge (only an explicit deletion of the website is purged)
  Scheduler::SuspendedUserCleanupScheduler.prepend(Ghostnode::PurgeGuard) unless Scheduler::SuspendedUserCleanupScheduler <= Ghostnode::PurgeGuard
end

# Mark every new web session with how it was created ('oidc' = GhostID sign-in, 'local' = password form). Ghostnode::Gate refuses
# local sessions except for the emergency accounts. Stored in the Rails session (encrypted and signed cookie), cleared on sign-out.
Warden::Manager.after_set_user except: :fetch do |user, warden, opts|
  next unless opts[:scope] == :user

  method = Ghostnode::Gate.login_method_for(warden.env)
  warden.raw_session[Ghostnode::Gate::LOGIN_KEY] = method

  # stage R5a: the role of a GhostID account is set from the website's rights at every GhostID sign-in (fresh answer)
  Ghostnode::Roles.sync(user, fresh: true) if method == 'oidc'
end
