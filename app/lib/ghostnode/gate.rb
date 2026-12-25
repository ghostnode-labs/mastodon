# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: the gates (stage R1b). Roles, bans, maintenance, panic and the age gate are decided by the GhostNode website
# (signed API, see Ghostnode::SiteApi, ghostsozials docs/PLAN.md sections 8 and 9) - never locally. Rules:
#   * fail closed: no verified "yes" from the website = "no" (moderation, admin, the adult gate, writing without a recent answer);
#   * reading stays possible while the website is unreachable (public pages and the own timeline);
#   * writing (posting, following, uploading ...) needs a positive answer that is at most 5 minutes old; if the website has
#     been unreachable for longer, nobody can write until it answers again;
#   * caches are short (gate answers: the website's ttl, at most 15 s; state: 5 s) and are cleared by user.changed / state.changed;
#   * the only place that decides about 18+ content is Ghostnode::Gate.adult? (neutral name, no wording in public UI).
# Switch: GHOSTNODE_GATE=true (set by the root-script role); without it the fork behaves like upstream.
#
# Sign-in (only GhostID): every web session is marked with how it was created (Warden hook in config/initializers/ghostnode_gate.rb):
# 'oidc' = GhostID sign-in, anything else = local password sign-in. A local password session is refused and ended, and local sign-up
# (web and API) is closed - except for the emergency accounts below.
#
# Emergency access (owner rule of the website: the owner is never locked out; the only protection is the sign-in with 2FA):
# GHOSTNODE_EMERGENCY_USER_IDS = local user ids (comma separated, set only by root in /etc/ghostnode/ghostsozials.env). Such an account
# may use the password form (/auth/sign_in?lokal=1) when it has local 2FA (TOTP or security key, enforced by Mastodon at sign-in).
# The website still decides whenever it answers; only when it does not answer (or the account has no GhostID identity yet) the
# emergency account passes every gate except 18+ (adult? never opens without the website). Every such pass is audited (security).
module Ghostnode
  module Gate
    extend ActiveSupport::Concern

    AREAS = %w(access write moderate admin adult).freeze
    GATE_TTL_MAX = 15
    STATE_TTL = 5
    WRITE_MAX_AGE = 300
    # Admin areas (stage R5a). Rights come from the website: social.moderate = reports and account actions (everything under
    # admin/ that is not listed here), federation.moderate = FEDERATION_PREFIXES, system.manage / level admin = ADMIN_ONLY_PREFIXES.
    # Admin passes every area.
    ADMIN_ONLY_PREFIXES = %w(
      admin/settings admin/roles admin/webhooks admin/email_domain_blocks admin/ip_blocks admin/canonical_email_blocks
      admin/software_updates admin/site_uploads admin/rules admin/announcements admin/warning_presets admin/terms_of_service
      admin/fasp admin/trends admin/username_blocks admin/custom_emojis admin/ghostnode
    ).freeze
    FEDERATION_PREFIXES = %w(
      admin/domain_blocks admin/domain_allows admin/export_domain_blocks admin/export_domain_allows admin/relays
      admin/instances admin/moderation_subscriptions admin/moderation_suggestions admin/server_stages
    ).freeze
    MODERATION_AREAS = %w(moderate federation).freeze
    ADMIN_CONTROLLER_ROOTS = %w(admin/ api/v1/admin/ api/v2/admin/ ghostnode/server_stages ghostnode/held_posts).freeze
    # reasons that really end the sessions; 'unknown' (website could not tell, e.g. an error on its side) never does
    END_SESSION_REASONS = %w(banned inactive no_access age).freeze
    PERMS = %w(social.access social.moderate federation.moderate system.manage).freeze
    EXEMPT = { 'auth/sessions' => %w(destroy), 'auth/omniauth_callbacks' => :all, 'ghostnode/site_api' => :all }.freeze
    # local sign-up is closed while the gate is on (accounts come only from GhostID), also when OMNIAUTH_ONLY is not set
    SIGNUP = { 'auth/registrations' => %w(new create), 'api/v1/accounts' => %w(create) }.freeze
    LOGIN_KEY = 'ghostnode.login'
    EMERGENCY_AUDIT_SECONDS = 600
    SUB_RE = /\A[1-9][0-9]{0,9}\z/
    PROVIDER = 'openid_connect'

    Result = Struct.new(:ok, :reason, :unreachable) do
      def ok?
        ok == true
      end
    end

    included do
      before_action :ghostnode_adult_view! # R5b: first, so that nothing below can read marked posts before the viewer is known
      before_action :ghostnode_gate!
      helper_method :ghostnode_adult_viewer? if respond_to?(:helper_method)
    end

    class << self
      def enabled?
        ENV['GHOSTNODE_GATE'] == 'true'
      end

      # local user ids of the emergency accounts (root-only env); at most 10, digits only
      def emergency_ids(env = ENV)
        env['GHOSTNODE_EMERGENCY_USER_IDS'].to_s.split(/[\s,]+/).grep(/\A[1-9][0-9]{0,18}\z/).first(10).map(&:to_i)
      end

      # emergency account = on the root list AND local 2FA switched on (without 2FA there is no emergency access at all)
      def emergency_user?(user)
        !user.nil? && emergency_ids.include?(user.id) && user.two_factor_enabled?
      rescue
        false
      end

      # how a web session was created; the Warden hook stores this in the (encrypted, signed) session
      def login_method_for(env)
        env['omniauth.auth'].present? ? 'oidc' : 'local'
      end

      def signup?(controller_path, action)
        SIGNUP[controller_path]&.include?(action.to_s) || false
      end

      # audit an emergency pass at most once per account, area and 10 minutes (queued; delivered when the website is back)
      def audit_emergency(user, sub, area, reason)
        first = with_redis { |r| r.set("ghostnode:emergency:#{user.id}:#{area}", '1', nx: true, ex: EMERGENCY_AUDIT_SECONDS) }
        return unless first

        Rails.logger.warn("ghostnode gate: emergency access user=#{user.id} area=#{area} reason=#{reason}")
        Ghostnode::Audit.write(action: 'gate.emergency', target: "user:#{user.id}", sub: sub, meta: { 'area' => area, 'reason' => reason }, level: 'security')
      rescue
        Ghostnode::Audit.write(action: 'gate.emergency', target: "user:#{user.id}", sub: sub, meta: { 'area' => area, 'reason' => reason }, level: 'security')
      end

      # GhostID number (OIDC sub) of a local user; nil = no GhostID identity (local password accounts are not allowed)
      def sub_for(user)
        return nil if user.nil?

        uid = Identity.find_by(user_id: user.id, provider: PROVIDER)&.uid.to_s
        SUB_RE.match?(uid) ? uid : nil
      end

      def adult_sub_for(account)
        sub_for(account&.user)
      end

      # THE one check point for 18+ content. Fresh answer (no cache), false on every doubt: panic, 18+ off, no GhostID, site down.
      def adult?(account)
        return false unless enabled?

        sub = adult_sub_for(account)
        return false if sub.nil? || adult_off?

        check(sub, 'adult', cache: false).ok?
      rescue
        false
      end

      def adult_off?
        s = state
        s['adult_off'] != false || s['panic'] != false || s['degraded'] == true
      rescue
        true
      end

      # Global state of the website: {'maintenance','panic','adult_off','degraded'}. Unreachable/untrusted => panic + adult off (fail closed).
      def state
        cached = read_json(state_key)
        return cached if cached && fresh?(cached, STATE_TTL)

        answer = SiteApi.call('state.get')
        state = if answer['ok'] == true
                  { 'maintenance' => answer['maintenance'] == true, 'panic' => answer['panic'] != false,
                    'adult_off' => answer['adult_off'] != false, 'degraded' => false, 'at' => now }
                else
                  failed_state
                end
        note_site_ok! if answer['ok'] == true
        write_json(state_key, state, 60)
        state
      rescue SiteApi::Error
        failed_state
      end

      # Gate answer for a GhostID number and area. Never raises; no verified answer => Result(ok: false, unreachable: true).
      def check(sub, area, cache: true)
        area = area.to_s
        return Result.new(false, 'bad_request', false) unless SUB_RE.match?(sub.to_s) && AREAS.include?(area)

        key = gate_key(sub, area)
        good_key = last_good_key(sub) # computed BEFORE the call: an answer that crosses a user.changed lands under the old epoch
        if cache
          cached = read_json(key)
          return Result.new(cached['ok'] == true, cached['reason'].to_s, false) if cached && fresh?(cached, cached['ttl'].to_i)
        end

        answer = SiteApi.call('gate.check', { 'sub' => sub.to_s, 'area' => area })
        ok = answer['ok'] == true
        reason = ok ? '' : answer['reason'].to_s.gsub(/[^a-z_]/, '')[0, 32]
        ttl = cache ? answer['ttl'].to_i.clamp(0, GATE_TTL_MAX) : 0
        note_site_ok!
        write_json(key, { 'ok' => ok, 'reason' => reason, 'at' => now, 'ttl' => ttl }, 60) if ttl.positive?
        write_json(good_key, { 'at' => now }, WRITE_MAX_AGE + 60) if ok && area == 'write'
        Result.new(ok, reason, false)
      rescue SiteApi::Error => e
        Rails.logger.warn("ghostnode gate #{area}: #{e.class}")
        if area == 'write' && stale_write_ok?(sub)
          Result.new(true, 'stale', false)
        else
          Result.new(false, 'unreachable', true)
        end
      rescue
        Result.new(false, 'unreachable', true)
      end

      # Live check of one website permission (perm.check; moderation rights count only with 2FA on the website's side). Never raises.
      def perm(sub, perm)
        return Result.new(false, 'bad_request', false) unless SUB_RE.match?(sub.to_s) && PERMS.include?(perm.to_s)

        key = "ghostnode:perm:#{epochs(sub).join(':')}:#{sub}:#{perm}"
        cached = read_json(key)
        return Result.new(cached['ok'] == true, cached['reason'].to_s, false) if cached && fresh?(cached, GATE_TTL_MAX)

        answer = SiteApi.call('perm.check', { 'sub' => sub.to_s, 'perm' => perm.to_s })
        ok = answer['ok'] == true
        note_site_ok!
        write_json(key, { 'ok' => ok, 'reason' => ok ? '' : 'forbidden', 'at' => now }, 60)
        Result.new(ok, ok ? '' : 'forbidden', false)
      rescue # SiteApi::Error and everything else: no verified answer
        Result.new(false, 'unreachable', true)
      end

      # Gate for a request area: access | write | moderate (social.moderate) | federation (federation.moderate) | admin.
      # moderate/federation need the website's "moderate" gate (access, 2FA, any moderation right) AND the exact right;
      # system.manage (admin) passes every area. Unreachable website = Result(unreachable), never a pass.
      def authorize_area(sub, area)
        return check(sub, area) unless MODERATION_AREAS.include?(area)

        base = check(sub, 'moderate')
        if base.ok?
          exact = perm(sub, area == 'federation' ? 'federation.moderate' : 'social.moderate')
          return exact if exact.ok? || exact.unreachable
        end
        admin = check(sub, 'admin')
        return admin if admin.ok? || admin.unreachable

        base.ok? ? Result.new(false, 'forbidden', false) : base
      end

      # /sidekiq and /pghero (routes.rb): the local role must allow it AND the website must say admin right now.
      # Fail closed when the website is unreachable - except for the emergency accounts (2FA), which pass audited.
      def devops_allowed?(user)
        return false unless user&.role&.can?(:view_devops)
        return true unless enabled?

        emergency = emergency_user?(user)
        sub = sub_for(user)
        if sub.nil?
          audit_emergency(user, nil, 'devops', 'no_identity') if emergency
          return emergency
        end

        result = check(sub, 'admin')
        if result.ok?
          audit_devops(user, sub)
          return true
        end

        audit_emergency(user, sub, 'devops', 'unreachable') if result.unreachable && emergency
        result.unreachable && emergency
      rescue
        false
      end

      # /sidekiq and /pghero are mounted outside every controller, so the gate's sign-in rule is checked here as well: only a
      # GhostID web session (marked 'oidc' by the Warden hook) or an emergency account - never a local password session of a
      # GhostID account (an old Mastodon password must not open the job and database consoles without the website's 2FA).
      def devops_session?(request)
        return true unless enabled?

        user = request.env['warden']&.user(:user)
        !user.nil? && (request.session[LOGIN_KEY] == 'oidc' || emergency_user?(user))
      rescue
        false
      end

      # every use of /sidekiq or /pghero goes to the website's audit log (at most once per account and 10 minutes)
      def audit_devops(user, sub)
        first = with_redis { |r| r.set("ghostnode:devops:#{user.id}", '1', nx: true, ex: EMERGENCY_AUDIT_SECONDS) }
        Ghostnode::Audit.write(action: 'gate.devops', target: "user:#{user.id}", sub: sub, level: 'security') if first
      rescue
        nil
      end

      # Writing is allowed on an answer that is at most 5 minutes old, and only while the website itself answered within 5 minutes.
      def stale_write_ok?(sub)
        good = read_json(last_good_key(sub))
        good.present? && fresh?(good, WRITE_MAX_AGE) && site_ok_at.positive? && now - site_ok_at <= WRITE_MAX_AGE
      end

      # Account data of the website (for later stages), cached 30 s; nil if not available.
      def user_state(sub, cache: true)
        return nil unless SUB_RE.match?(sub.to_s)

        key = "ghostnode:user:#{epochs(sub).join(':')}:#{sub}"
        cached = cache ? read_json(key) : nil
        return cached if cached && fresh?(cached, 30)

        answer = SiteApi.call('user.get', { 'sub' => sub.to_s })
        return nil unless answer['ok'] == true

        note_site_ok!
        data = answer.slice('found', 'active', 'banned', 'deleted', 'username', 'display', 'locale', 'roles', 'perms', 'level', 'root', 'ids', 'twofa_ok').merge('at' => now)
        write_json(key, data, 120)
        data
      rescue SiteApi::Error
        nil
      end

      # user.changed: forget everything cached for this account
      def invalidate_user(sub)
        with_redis { |r| r.incr("ghostnode:epoch:#{sub}") }
      rescue
        nil
      end

      # GHOSTNODE (R5d): the current cache epoch (global + per person) as a string for other caches that must follow user.changed /
      # state.changed (Ghostnode::PrivateMedia.gate_open?). Never matches when Redis is unreadable (=> no caching there).
      def cache_epoch(sub = nil)
        epochs(sub).join(':')
      end

      # state.changed: forget all cached gate answers and the state
      def invalidate_all
        with_redis do |r|
          r.incr('ghostnode:epoch')
          r.del(state_key)
        end
      rescue
        nil
      end

      def site_ok_at
        with_redis { |r| r.get('ghostnode:site_ok_at').to_i }
      rescue
        0
      end

      def note_site_ok!
        with_redis { |r| r.set('ghostnode:site_ok_at', now.to_s, ex: 86_400) }
      rescue
        nil
      end

      # Which area a request needs: admin / federation / moderation controllers, writing or reading.
      def area_for(controller_path, http_method)
        if controller_path.start_with?(*ADMIN_CONTROLLER_ROOTS)
          path = controller_path.sub(%r{\Aghostnode/server_stages}, 'admin/server_stages').delete_prefix('api/v1/').delete_prefix('api/v2/')
          return 'admin' if prefix_match?(ADMIN_ONLY_PREFIXES, path)
          return 'federation' if prefix_match?(FEDERATION_PREFIXES, path)

          return 'moderate'
        end
        %w(GET HEAD OPTIONS).include?(http_method.to_s.upcase) ? 'access' : 'write'
      end

      def prefix_match?(prefixes, path)
        prefixes.any? { |p| path == p || path.start_with?("#{p}/") }
      end

      # Requests that never show marked posts, whoever asks (stage R5b, Ghostnode::AdultView): federation (ActivityPub), feeds (RSS/Atom),
      # OEmbed, and every other answer that is not a normal web page or a client-API call (any other JSON/XML).
      def adult_closed_request?(controller_path, request, action = nil)
        return true if controller_path.start_with?('activitypub/', 'well_known/', 'api/o_embed', 'api/v1/streaming')
        # embeds live on other sites and their answer is cached publicly (StatusesController#embed: expires_in public) - never open
        return true if controller_path == 'statuses' && action.to_s == 'embed'
        return false if controller_path.start_with?('api/')

        !request.format.html?
      rescue
        true
      end

      def exempt?(controller_path, action)
        rule = EXEMPT[controller_path]
        rule == :all || (rule.is_a?(Array) && rule.include?(action.to_s))
      end

      def now
        Time.now.to_i
      end

      private

      def failed_state
        { 'maintenance' => false, 'panic' => true, 'adult_off' => true, 'degraded' => true, 'at' => now }
      end

      def fresh?(entry, ttl)
        entry['at'].is_a?(Integer) && ttl.positive? && (now - entry['at']).between?(0, ttl)
      end

      def epochs(sub = nil)
        with_redis { |r| [r.get('ghostnode:epoch').to_i, sub ? r.get("ghostnode:epoch:#{sub}").to_i : 0] }
      rescue
        [now, now] # Redis unreadable: a key that never matches => no cache
      end

      def gate_key(sub, area)
        "ghostnode:gate:#{epochs(sub).join(':')}:#{sub}:#{area}"
      end

      def last_good_key(sub)
        "ghostnode:gate_ok:#{epochs(sub).join(':')}:#{sub}"
      end

      def state_key
        "ghostnode:state:#{epochs.first}"
      end

      def read_json(key)
        raw = with_redis { |r| r.get(key) }
        raw ? JSON.parse(raw) : nil
      rescue
        nil
      end

      def write_json(key, value, seconds)
        with_redis { |r| r.set(key, JSON.generate(value), ex: seconds) }
      rescue
        nil
      end

      def with_redis(&block)
        RedisConnection.with(&block)
      end
    end

    private

    # before_action of ApplicationController (and so of every web and API controller)
    def ghostnode_gate!
      return unless Ghostnode::Gate.enabled?
      return ghostnode_gate_deny!(403, 'signup_closed') if Ghostnode::Gate.signup?(controller_path, action_name)
      return if Ghostnode::Gate.exempt?(controller_path, action_name)

      user = current_user
      return if user.nil? # anonymous: public reading stays possible

      emergency = Ghostnode::Gate.emergency_user?(user)
      unless emergency || ghostnode_token_auth? || session[Ghostnode::Gate::LOGIN_KEY] == 'oidc'
        ghostnode_end_session!
        return ghostnode_gate_deny!(403, 'local_login')
      end

      sub = Ghostnode::Gate.sub_for(user)
      area = Ghostnode::Gate.area_for(controller_path, request.request_method)
      if sub.nil?
        return Ghostnode::Gate.audit_emergency(user, nil, area, 'no_identity') if emergency

        return ghostnode_gate_deny!(403, 'no_identity')
      end

      result = Ghostnode::Gate.authorize_area(sub, area)
      if result.ok?
        Ghostnode::Roles.sync_lazily(user) if user.role_id.present? # a role that was taken away on the website ends here at the latest
        return
      end
      return if result.unreachable && area == 'access' # reading continues while the website is down
      return Ghostnode::Gate.audit_emergency(user, sub, area, 'unreachable') if result.unreachable && emergency

      if result.unreachable
        response.set_header('Retry-After', '30')
        return ghostnode_gate_deny!(503, 'unavailable')
      end

      Ghostnode::SiteEvents.revoke_sessions(user) if Ghostnode::Gate::END_SESSION_REASONS.include?(result.reason)
      ghostnode_gate_deny!(403, result.reason)
    end

    # Stage R5b: tells the one reading check point (Ghostnode::AdultView) who is asking. Lazy: the website is asked only when a
    # Status query is built, and only once per request. Federation, feeds and OEmbed are closed whatever the session says.
    def ghostnode_adult_view!
      if Ghostnode::Gate.adult_closed_request?(controller_path, request, action_name)
        Ghostnode::AdultView.close!
      else
        Ghostnode::AdultView.open_for!(-> { current_user&.account })
      end
    end

    # Viewer passes the one 18+ check point (fresh answer, once per request) - for views that show something only behind the gate
    def ghostnode_adult_viewer?
      return @ghostnode_adult_viewer if defined?(@ghostnode_adult_viewer)

      @ghostnode_adult_viewer = current_user.present? && Ghostnode::Gate.adult?(current_user.account)
    end

    # the request is authenticated by an OAuth token (API clients, the web app's own token) and not by the session cookie;
    # such tokens can only be issued from a gated web session (OAuth authorize runs through this gate)
    def ghostnode_token_auth?
      respond_to?(:current_resource_owner, true) && current_resource_owner.present?
    rescue
      false
    end

    def ghostnode_end_session!
      sign_out(:user) if respond_to?(:sign_out, true)
    rescue
      nil
    end

    def ghostnode_gate_deny!(status, reason)
      text = status == 503 ? 'Vorübergehend nicht verfügbar.' : 'Zugriff nicht erlaubt.'
      if request.format.json? || controller_path.start_with?('api/') || request.xhr?
        render json: { error: text, ghostnode: reason }, status: status
      else
        render plain: text, status: status
      end
    end
  end
end
