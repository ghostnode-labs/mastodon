# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: strict settings of the GhostID sign-in (OpenID Connect with omniauth_openid_connect, stage R1b).
# Applied from config/initializers/3_omniauth.rb when GHOSTNODE_GATE=true. Checked against the strategy 0.8.2:
#   * Authorization Code flow with PKCE S256 (strategy option pkce) - was off unless OIDC_USE_PKCE=true
#   * state (send_state/require_state, compared with the session value) and nonce (send_nonce, id_token nonce) always on
#   * id_token: only RS256 (client_signing_alg), signature from the website's JWKS, iss exact, aud = client id, exp
#   * the redirect address is exactly https://<web domain>/auth/oidc/callback (callback_path + one route in config/initializers/ghostnode_gate.rb)
#   * local registration and password sessions are refused by Ghostnode::Gate (sign-up closed, sessions marked by how they were
#     created), so OMNIAUTH_ONLY is not required: the password form stays reachable as the owner's emergency way in
#     (GHOSTNODE_ONE_CLICK_SSO, /auth/sign_in?lokal=1) and works only for GHOSTNODE_EMERGENCY_USER_IDS with local 2FA
# Invalid or missing settings raise at boot: better no sign-in than a weak one (fail closed).
module Ghostnode
  module OidcConfig
    CALLBACK_PATH = '/auth/oidc/callback'

    module_function

    def strict?(env = ENV)
      env['GHOSTNODE_GATE'] == 'true'
    end

    def callback_url(web_domain)
      "https://#{web_domain}#{CALLBACK_PATH}"
    end

    # Hardens the options hash (modified in place and returned); raises ArgumentError when something does not fit.
    def harden!(options, web_domain:)
      problems = []
      problems << 'OIDC_ISSUER must be an https address' unless options[:issuer].to_s.start_with?('https://')
      problems << 'OIDC_CLIENT_ID is missing' if options.dig(:client_options, :identifier).to_s.empty?
      problems << 'OIDC_CLIENT_SECRET is missing' if options.dig(:client_options, :secret).to_s.empty?
      problems << "OIDC_REDIRECT_URI must be exactly #{callback_url(web_domain)}" unless options.dig(:client_options, :redirect_uri) == callback_url(web_domain)
      problems << 'OIDC_RESPONSE_TYPE must be code' if options[:response_type] && options[:response_type].to_s != 'code'
      %i(authorization_endpoint token_endpoint userinfo_endpoint jwks_uri).each do |name|
        value = options.dig(:client_options, name)
        problems << "OIDC endpoint #{name} must be https" if value && !value.to_s.start_with?('https://')
      end
      raise ArgumentError, "GhostID sign-in is not strict enough: #{problems.join('; ')}" if problems.any?

      options[:pkce] = true
      options[:send_nonce] = true
      options[:send_state] = true
      options[:require_state] = true
      options[:response_type] = 'code'
      options[:client_signing_alg] = :RS256
      options[:callback_path] = CALLBACK_PATH
      options.delete(:pkce_options) # keep the strategy default: code_challenge_method S256
      options
    end
  end
end
