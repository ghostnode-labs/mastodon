# frozen_string_literal: true

require 'rails_helper'

# GhostNode: GhostID sign-in end to end through the real Rails stack (stage R1b): OmniAuth middleware on /auth/oidc/callback ->
# route -> Auth::OmniauthCallbacksController -> Warden hook marks the session 'oidc' -> the gate lets the session through.
# The strategy's own checks (PKCE, state, nonce, RS256) are covered in oidc_config_spec.rb; here OmniAuth's test mode stands in.
# Runs only when the process was booted with the strict GhostID settings, e.g.:
#   GHOSTNODE_GATE=true OIDC_ENABLED=true OIDC_SCOPE=openid,profile OIDC_ISSUER=https://site.example OIDC_CLIENT_ID=c OIDC_CLIENT_SECRET=s
#   OIDC_UID_FIELD=sub OIDC_REDIRECT_URI=https://<LOCAL_DOMAIN>/auth/oidc/callback OIDC_AUTH_ENDPOINT=https://site.example/oauth/authorize
#   OIDC_TOKEN_ENDPOINT=https://site.example/oauth/token OIDC_USER_INFO_ENDPOINT=https://site.example/oauth/userinfo
#   OIDC_JWKS_URI=https://site.example/oauth/jwks bin/rspec spec/ghostnode/oidc_login_e2e_spec.rb
RSpec.describe 'GhostID sign-in end to end', :ghostnode, if: Rails.configuration.x.omniauth.oidc_enabled? && ENV['GHOSTNODE_GATE'] == 'true', type: :request do
  around do |example|
    test_mode = OmniAuth.config.test_mode
    OmniAuth.config.test_mode = true
    ClimateControl.modify(ghostnode_env) { example.run }
  ensure
    OmniAuth.config.test_mode = test_mode
    OmniAuth.config.mock_auth[:openid_connect] = nil
  end

  let!(:user) { ghostnode_user(sub: '42') }

  it 'signs in on the registered callback path and the gate accepts the GhostID session' do
    stub_open_site
    mock_omniauth(:openid_connect, { provider: 'openid_connect', uid: '42', info: { email: user.email, nickname: 'ghost' } })
    get '/auth/oidc/callback'
    expect(response).to have_http_status(:redirect)
    expect(response.location).to_not include('/auth/sign_in')
    get '/settings/profile'
    expect(response).to have_http_status(200)
  end

  it 'still refuses a password session of the same account' do
    stub_open_site
    user.update!(password: 'emergency-test-password')
    post '/auth/sign_in', params: { user: { email: user.email, password: 'emergency-test-password' } }
    get '/settings/profile'
    expect(response).to have_http_status(403)
  end
end
