# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode: a fake GhostNode website for specs (WebMock only, no real server). Keys are test-only (see spec/fixtures/ghostnode).
module GhostnodeSiteHelpers
  SITE_URL = 'https://site.example'
  SECRET = 'TEST-ONLY-vector-secret-ghostsozials-0123456789ABCDEFGHIJ'
  SECRET_PREV = 'TEST-ONLY-previous-secret-ghostsozials-0123456789ABCDEFG'

  def ghostnode_env(extra = {})
    { GHOSTNODE_GATE: 'true', GHOSTSOZIALS_SITE_URL: SITE_URL, GHOSTSOZIALS_SITE_KID: 'k1', GHOSTSOZIALS_SITE_SECRET: SECRET,
      GHOSTSOZIALS_SITE_KID_PREV: 'k0', GHOSTSOZIALS_SITE_SECRET_PREV: SECRET_PREV }.merge(extra)
  end

  def site_key(context, secret = SECRET)
    Ghostnode::SiteApi.key(secret, context)
  end

  def sign_for_site(raw)
    Ghostnode::SiteApi.sign(raw, site_key(Ghostnode::SiteApi::CTX_TO_SITE))
  end

  # A signed request as the website would send it to /siteapi
  def site_request(act, params = {}, ts: Time.now.to_i, n: SecureRandom.hex(16), kid: 'k1', secret: SECRET, t: 'q')
    raw = JSON.generate({ 't' => t, 'act' => act, 'ts' => ts, 'n' => n }.merge(params))
    [raw, Ghostnode::SiteApi.sign(raw, site_key(Ghostnode::SiteApi::CTX_TO_SOZ, secret)), kid]
  end

  def verify_reply(code_body_kid_sig, request_raw)
    _code, body, kid, sig = code_body_kid_sig
    Ghostnode::SiteApi.sig_ok?(body, sig, site_key(Ghostnode::SiteApi::CTX_TO_SITE)) && kid == 'k1' &&
      JSON.parse(body)['n'] == JSON.parse(request_raw)['n']
  end

  # Stubs POST <SITE_URL>/sozapi.php. The block gets (act, request body hash) and returns the data of the answer (Hash),
  # or [HTTP status, Hash]. Requests with a bad signature are answered like the real website (unsigned 401).
  def stub_site(&handler)
    stub_request(:post, "#{SITE_URL}/sozapi.php").to_return do |request|
      raw = request.body
      body = JSON.parse(raw)
      next { status: 401, body: '{"ok":false,"error":"bad_auth"}' } unless Ghostnode::SiteApi.sig_ok?(raw, request.headers['X-Gn-Sig'], site_key(Ghostnode::SiteApi::CTX_TO_SITE))

      data = yield(body['act'], body)
      status, data = data.is_a?(Array) ? data : [200, data]
      answer = JSON.generate({ 't' => 'r', 'n' => body['n'], 'ts' => Time.now.to_i, 'act' => body['act'] }.merge(data))
      { status: status, body: answer, headers: { 'X-GN-Kid' => 'k1', 'X-GN-Sig' => Ghostnode::SiteApi.sign(answer, site_key(Ghostnode::SiteApi::CTX_TO_SOZ)) } }
    end
  end

  # standard site: everybody may do everything, state calm
  def stub_open_site(gates: {}, user: {}, perms: nil)
    stub_site do |act, body|
      case act
      when 'gate.check'
        (gates[body['area'].to_sym] || { 'ok' => true, 'reason' => '', 'ttl' => 15 }).then { |g| g.is_a?(Proc) ? g.call(body) : g }
      when 'state.get' then { 'ok' => true, 'maintenance' => false, 'panic' => false, 'adult_off' => false, 'version' => 1 }
      when 'user.get' then { 'ok' => true, 'found' => true, 'active' => true, 'banned' => false, 'deleted' => false, 'username' => 'u', 'roles' => [], 'perms' => [], 'twofa_ok' => true }.merge(user)
      when 'perm.check' then { 'ok' => perms.nil? || Array(perms).include?(body['perm']) }
      when 'audit.write' then { 'ok' => true, 'id' => 1 }
      else { 'ok' => false, 'error' => 'unknown_act' }
      end
    end
  end

  # a role set by the test itself (people cannot do it for GhostID accounts, see Ghostnode::RoleGuard)
  def give_role(user, role)
    Ghostnode::Roles.syncing { user.update!(role: role) }
    user
  end

  def ghostnode_user(sub: '42')
    user = Fabricate(:user)
    Identity.create!(user: user, provider: 'openid_connect', uid: sub)
    user
  end
end

RSpec.configure do |config|
  config.include GhostnodeSiteHelpers, :ghostnode
end
