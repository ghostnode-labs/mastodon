# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: signed server-to-server API between GhostSocials and the GhostNode website (stage R1b).
# Own implementation of the contract in ghostsozials docs/PLAN.md section 8 (website side: inc/modules/sozapi.php).
#
#   GhostSocials -> website: POST <GHOSTSOZIALS_SITE_URL>/sozapi.php       (Ghostnode::SiteApi.call)
#   website -> GhostSocials: POST /siteapi                                  (Ghostnode::SiteApi.receive, controller Ghostnode::SiteApiController)
#
# Headers X-GN-Kid (key id) and X-GN-Sig = base64url (no padding) of HMAC-SHA256(key, RAW body). The key is derived with
# HKDF-SHA256 (RFC 5869, empty salt, 32 bytes) from the shared secret string with one context per sender:
#   ghostsozials-to-site-v1  everything GhostSocials sends (its requests AND its responses on /siteapi)
#   site-to-ghostsozials-v1  everything the website sends   (its requests AND its responses)
# Request body {"t":"q","act","ts","n"(32 hex)}, window +-120 s, <= 64 KB, nonce used once. Response {"t":"r","n":<request n>,
# "ts","act","ok",...} signed and bound to the request; anything that does not verify strictly is treated as "no" (fail closed).
# Configuration only from the environment (/etc/ghostnode/ghostsozials.env): GHOSTSOZIALS_SITE_URL, _SITE_KID, _SITE_SECRET,
# _SITE_KID_PREV, _SITE_SECRET_PREV (key rotation: both secrets valid for receiving, sending uses the first).
require 'net/http'
require 'openssl'
require 'json'
require 'base64'

module Ghostnode
  module SiteApi
    CTX_TO_SITE = 'ghostsozials-to-site-v1'
    CTX_TO_SOZ = 'site-to-ghostsozials-v1'
    TARGET_PATH = '/sozapi.php'
    WINDOW = 120
    MAX_BODY = 65_536
    NONCE_TTL = 600
    CONNECT_TIMEOUT = 2
    TOTAL_TIMEOUT = 4
    CIRCUIT_SECONDS = 3
    ACTS_OUT = %w(user.get gate.check state.get perm.check audit.write club.list club.events report.adult).freeze
    ACTS_IN = %w(user.changed state.changed club.sync ping account.alias peer.list peer.report peer.release peer.drop peer.authority).freeze
    FIELDS_USER = %w(active ban name roles perms 2fa deleted sessions).freeze
    FIELDS_STATE = %w(panic maintenance lever).freeze
    # website actor addresses accepted by account.alias (R6b): https://<website host>/ap/u/<name>, same name rule as the website (ME_SLUG_RE)
    ALIAS_PATH_RE = %r{\A/ap/u/[a-z0-9][a-z0-9_-]{2,23}\z}
    SECRET_RE = /\A[A-Za-z0-9_-]{43,256}\z/
    KID_RE = /\A[A-Za-z0-9_-]{1,16}\z/
    SIG_RE = /\A[A-Za-z0-9_-]{43}\z/
    NONCE_RE = /\A[0-9a-f]{32}\z/
    RESERVED = %w(t act ts n).freeze

    class Error < StandardError; end
    class NotConfigured < Error; end
    # no verdict: transport problem or circuit open
    class Unreachable < Error; end
    # answer without valid signature / binding / time
    class Untrusted < Error; end

    # signed answer with an HTTP status other than 200
    class Rejected < Error
      attr_reader :code

      def initialize(message, code)
        super(message)
        @code = code
      end
    end

    Config = Struct.new(:url, :keys, :kid, :prev) do
      def configured?
        !kid.to_s.empty? && !keys.empty?
      end

      def send?
        configured? && !url.to_s.empty?
      end
    end

    module_function

    # --- configuration -------------------------------------------------------------------------

    def config(env = ENV)
      kid = clean_kid(env['GHOSTSOZIALS_SITE_KID'].presence || 'k1')
      secret = env['GHOSTSOZIALS_SITE_SECRET'].to_s
      keys = {}
      keys[kid] = secret if kid && secret_ok?(secret)
      prev_kid = clean_kid(env['GHOSTSOZIALS_SITE_KID_PREV'])
      prev_secret = env['GHOSTSOZIALS_SITE_SECRET_PREV'].to_s
      prev = ''
      if keys.any? && prev_kid && prev_kid != kid && secret_ok?(prev_secret) && !ActiveSupport::SecurityUtils.secure_compare(secret, prev_secret)
        keys[prev_kid] = prev_secret
        prev = prev_kid
      end
      Config.new(clean_url(env['GHOSTSOZIALS_SITE_URL']), keys, keys.any? ? kid : '', prev)
    end

    def configured?
      config.configured?
    end

    # Host of the website's old ActivityPub actors (account.alias): GHOSTSOZIALS_SITE_ACTOR_HOST, else the host of OIDC_ISSUER (the website).
    # Nothing configured -> nil (account.alias is refused, fail closed).
    def website_actor_host(env = ENV)
      explicit = env['GHOSTSOZIALS_SITE_ACTOR_HOST'].to_s.strip.downcase
      host = explicit.presence || URI.parse(env['OIDC_ISSUER'].to_s).host.to_s.downcase.presence
      host if host && /\A([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,63}\z/.match?(host)
    rescue URI::InvalidURIError
      nil
    end

    # same rule as the website (sozapi_cfg): base64url, 43..256 characters, at least 16 different characters (no placeholders)
    def secret_ok?(value)
      SECRET_RE.match?(value) && value.chars.uniq.size >= 16
    end

    def clean_kid(value)
      KID_RE.match?(value.to_s) ? value.to_s : nil
    end

    # Fixed target from the configuration, never from data: https://host[:port] or http://127.0.0.1|[::1]:port; no path/query/login part.
    def clean_url(value)
      url = value.to_s.strip.chomp('/')
      return '' if url.length > 200
      return url if %r{\Ahttps://([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,63}(:[0-9]{2,5})?\z}.match?(url)
      return url if %r{\Ahttp://(127\.0\.0\.1|\[::1\]):[0-9]{2,5}\z}.match?(url)

      ''
    end

    # --- signing -------------------------------------------------------------------------------

    def key(secret, context)
      OpenSSL::KDF.hkdf(secret, salt: '', info: context, length: 32, hash: 'SHA256')
    end

    def b64(bytes)
      Base64.urlsafe_encode64(bytes, padding: false)
    end

    def sign(raw, key)
      b64(OpenSSL::HMAC.digest('SHA256', key, raw))
    end

    def sig_ok?(raw, sig, key)
      SIG_RE.match?(sig.to_s) && ActiveSupport::SecurityUtils.secure_compare(sign(raw, key), sig.to_s)
    end

    # --- sending: GhostSocials -> website ------------------------------------------------------

    # Returns the verified answer (Hash, string keys). Callers must treat everything except `ok == true` as "no".
    # Raises Unreachable / Untrusted / Rejected / NotConfigured; there is never a "yes" without a valid signed answer.
    def call(act, params = {}, now: Time.now.to_i)
      cfg = config
      raise NotConfigured, 'GhostSocials site API is not configured' unless cfg.send?
      raise ArgumentError, "unknown act #{act}" unless ACTS_OUT.include?(act)
      raise Unreachable, 'site API circuit open' if circuit_open?(now)

      kid = cfg.kid
      secret = cfg.keys.fetch(kid)
      nonce = SecureRandom.hex(16)
      body = JSON.generate({ 't' => 'q', 'act' => act, 'ts' => now, 'n' => nonce }.merge(params.to_h.stringify_keys.except(*RESERVED)))
      raise Unreachable, 'request too large' if body.bytesize > MAX_BODY

      headers = { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-GN-Kid' => kid,
                  'X-GN-Sig' => sign(body, key(secret, CTX_TO_SITE)), 'User-Agent' => 'GhostSocials' }
      code, raw, response_headers = post(URI.parse(cfg.url + TARGET_PATH), body, headers)
      verify_response(raw, response_headers['x-gn-sig'], response_headers['x-gn-kid'], kid, secret, nonce, act, code, now)
    rescue Unreachable
      trip_circuit(now)
      raise
    end

    # Pure check of an answer (also used with the test vectors). Raises Untrusted or Rejected.
    def verify_response(raw, sig, response_kid, kid, secret, nonce, act, code, now)
      raise Untrusted, 'answer not trusted (signature/key id)' if raw.to_s.empty? || raw.bytesize > MAX_BODY || response_kid.to_s != kid ||
        !sig_ok?(raw, sig, key(secret, CTX_TO_SOZ))

      json = parse_json(raw)
      raise Untrusted, 'answer does not belong to this request' unless json.is_a?(Hash) && json['t'] == 'r' && json['n'].is_a?(String) &&
        ActiveSupport::SecurityUtils.secure_compare(json['n'], nonce) && json['act'] == act
      raise Untrusted, 'answer too old or too new' unless json['ts'].is_a?(Integer) && (now - json['ts']).abs <= WINDOW
      raise Rejected.new("site rejected (#{json['error'].to_s.gsub(/[^a-z_]/, '')[0, 32]})", code.to_i) unless code.to_i == 200

      json
    end

    def post(uri, body, headers)
      http = Net::HTTP.new(uri.hostname, uri.port, nil) # nil: no proxy
      http.use_ssl = uri.scheme == 'https'
      http.verify_mode = OpenSSL::SSL::VERIFY_PEER
      http.open_timeout = CONNECT_TIMEOUT
      http.read_timeout = TOTAL_TIMEOUT
      http.write_timeout = TOTAL_TIMEOUT
      Timeout.timeout(TOTAL_TIMEOUT + 0.5) do # no redirects are followed (Net::HTTP never does)
        http.start do |connection|
          request = Net::HTTP::Post.new(uri.request_uri, headers)
          request.body = body
          connection.request(request) do |response|
            buffer = +''
            response.read_body do |chunk|
              buffer << chunk
              raise Untrusted, 'answer too large' if buffer.bytesize > MAX_BODY
            end
            return [response.code.to_i, buffer, response.each_header.to_h { |k, v| [k.downcase, v] }]
          end
        end
      end
    rescue Untrusted
      raise
    rescue Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, IOError, Net::ProtocolError => e
      raise Unreachable, "site not reachable (#{e.class})"
    end

    # After a transport failure the next calls fail fast for a few seconds (no 2 s wait per request while the site is down).
    def circuit_open?(now)
      with_redis { |r| r.get('ghostnode:siteapi:down_until').to_i > now }
    rescue
      false
    end

    def trip_circuit(now)
      with_redis { |r| r.set('ghostnode:siteapi:down_until', (now + CIRCUIT_SECONDS).to_s, ex: 60) }
    rescue
      nil
    end

    # --- receiving: website -> GhostSocials ----------------------------------------------------

    # -> [HTTP status, JSON body, key id for X-GN-Kid or nil, signature for X-GN-Sig or nil].
    # Failures before a valid signature answer without signature and without details; after it every answer is signed.
    def receive(raw, sig, kid, now: Time.now.to_i)
      plain = ->(code, error) { [code, JSON.generate({ 'ok' => false, 'error' => error }), nil, nil] }
      cfg = config
      return plain.call(503, 'not_configured') unless cfg.configured?
      return plain.call(raw.to_s.bytesize > MAX_BODY ? 413 : 400, 'bad_request') if raw.to_s.empty? || raw.bytesize > MAX_BODY

      secret = cfg.keys[kid.to_s]
      return plain.call(401, 'bad_auth') if secret.nil? || !sig_ok?(raw, sig, key(secret, CTX_TO_SOZ))

      out_key = key(secret, CTX_TO_SITE)
      json = parse_json(raw)
      nonce = json.is_a?(Hash) && json['n'].is_a?(String) && NONCE_RE.match?(json['n']) ? json['n'] : nil
      act = json.is_a?(Hash) && json['act'].is_a?(String) && json['act'].length <= 32 ? json['act'] : ''
      return plain.call(400, 'bad_request') unless nonce

      reply = lambda do |code, data|
        body = JSON.generate({ 't' => 'r', 'n' => nonce, 'ts' => now, 'act' => act }.merge(data))
        [code, body, kid.to_s, sign(body, out_key)]
      end
      return reply.call(400, { 'ok' => false, 'error' => 'bad_request' }) unless json['t'] == 'q'
      return reply.call(403, { 'ok' => false, 'error' => 'stale' }) unless json['ts'].is_a?(Integer) && (now - json['ts']).abs <= WINDOW

      fresh = nonce_new?(nonce)
      return reply.call(503, { 'ok' => false, 'error' => 'unavailable' }) if fresh.nil?
      return reply.call(403, { 'ok' => false, 'error' => 'replay' }) unless fresh
      return reply.call(400, { 'ok' => false, 'error' => 'unknown_act' }) unless ACTS_IN.include?(act)

      begin
        reply.call(200, { 'ok' => true }.merge(Ghostnode::SiteEvents.handle(act, json)))
      rescue Ghostnode::SiteEvents::BadRequest => e
        reply.call(400, { 'ok' => false, 'error' => e.message })
      rescue => e
        Rails.logger.error("ghostnode siteapi #{act}: #{e.class}")
        reply.call(500, { 'ok' => false, 'error' => 'internal' })
      end
    rescue => e
      Rails.logger.error("ghostnode siteapi: #{e.class}")
      [500, JSON.generate({ 'ok' => false, 'error' => 'internal' }), nil, nil]
    end

    # true = new, false = seen before, nil = cannot decide (Redis down: fail closed)
    def nonce_new?(nonce)
      with_redis { |r| r.set("ghostnode:siteapi:nonce:#{nonce}", '1', nx: true, ex: NONCE_TTL) ? true : false }
    rescue
      nil
    end

    def parse_json(raw)
      JSON.parse(raw, max_nesting: 8)
    rescue JSON::ParserError, EncodingError
      nil
    end

    def with_redis(&block)
      RedisConnection.with(&block)
    end
  end
end
