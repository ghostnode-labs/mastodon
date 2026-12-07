# frozen_string_literal: true

# GhostNode fork: sign-in straight through GhostNode (OIDC).
#
# Upstream only offers the one-click login together with OMNIAUTH_ONLY=true, which also hides the
# password form. GhostNode keeps the password form reachable at /auth/sign_in as an emergency way in
# for the local owner account, so GHOSTNODE_ONE_CLICK_SSO=true enables the one-click flow without it.
module GhostnodeSso
  module_function

  def one_click?
    return false unless ENV['ONE_CLICK_SSO_LOGIN'] == 'true'
    return false unless ENV['OMNIAUTH_ONLY'] == 'true' || ENV['GHOSTNODE_ONE_CLICK_SSO'] == 'true'

    Devise.omniauth_providers.length == 1
  end

  # Username for a new account created through SSO: the GhostNode user name (OIDC preferred_username,
  # which omniauth_openid_connect puts into info.nickname) instead of the numeric subject id. The
  # identity itself stays bound to the subject id (OIDC_UID_FIELD=sub).
  def username_source(auth)
    auth.info&.nickname.to_s.presence || auth.uid.to_s
  end
end
