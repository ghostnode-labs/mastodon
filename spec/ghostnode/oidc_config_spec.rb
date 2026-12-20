# frozen_string_literal: true

require 'rails_helper'

# GhostNode: strict GhostID sign-in (PKCE S256, state, nonce, RS256, exact redirect) - stage R1b.
# The real omniauth_openid_connect strategy runs against a fake identity provider (WebMock, test keys).
RSpec.describe Ghostnode::OidcConfig do
  let(:web_domain) { 'social.example' }
  let(:redirect) { 'https://social.example/auth/oidc/callback' }
  let(:base_options) do
    { issuer: 'https://site.example', scope: [:openid, :profile, :email], uid_field: 'sub',
      client_options: { identifier: 'client-1', secret: 'client-secret-value', redirect_uri: redirect,
                        authorization_endpoint: 'https://site.example/oauth/authorize', token_endpoint: 'https://site.example/oauth/token',
                        userinfo_endpoint: 'https://site.example/oauth/userinfo', jwks_uri: 'https://site.example/oauth/jwks' } }
  end
  let(:env) { { 'GHOSTNODE_GATE' => 'true', 'OMNIAUTH_ONLY' => 'true' } }

  describe '.harden!' do
    it 'turns PKCE, nonce, state, RS256 and the callback path on and keeps the S256 default' do
      options = described_class.harden!(base_options.deep_dup.merge(pkce: false, send_nonce: false, response_type: 'code'), web_domain: web_domain, env: env)
      expect(options).to include(pkce: true, send_nonce: true, send_state: true, require_state: true, client_signing_alg: :RS256, response_type: 'code', callback_path: '/auth/oidc/callback')
      expect(options).to_not have_key(:pkce_options)
    end

    it 'refuses (fail closed) when something does not fit' do
      expect { described_class.harden!(base_options.deep_dup, web_domain: web_domain, env: env.merge('OMNIAUTH_ONLY' => 'false')) }.to raise_error(ArgumentError, /OMNIAUTH_ONLY/)
      expect { described_class.harden!(base_options.deep_dup.tap { |o| o[:client_options][:redirect_uri] = 'https://social.example/auth/auth/openid_connect/callback' }, web_domain: web_domain, env: env) }.to raise_error(ArgumentError, /exactly/)
      expect { described_class.harden!(base_options.deep_dup.tap { |o| o[:client_options][:redirect_uri] = 'http://social.example/auth/oidc/callback' }, web_domain: web_domain, env: env) }.to raise_error(ArgumentError)
      expect { described_class.harden!(base_options.deep_dup.tap { |o| o[:issuer] = 'http://site.example' }, web_domain: web_domain, env: env) }.to raise_error(ArgumentError, /https/)
      expect { described_class.harden!(base_options.deep_dup.tap { |o| o[:client_options][:jwks_uri] = 'http://site.example/jwks' }, web_domain: web_domain, env: env) }.to raise_error(ArgumentError, /jwks_uri/)
      expect { described_class.harden!(base_options.deep_dup.merge(response_type: 'id_token'), web_domain: web_domain, env: env) }.to raise_error(ArgumentError, /code/)
      expect { described_class.harden!(base_options.deep_dup.tap { |o| o[:client_options].delete(:secret) }, web_domain: web_domain, env: env) }.to raise_error(ArgumentError, /SECRET/)
    end

    it 'is only active with GHOSTNODE_GATE=true' do
      expect(described_class.strict?('GHOSTNODE_GATE' => 'true')).to be true
      expect(described_class.strict?({})).to be false
    end
  end

  describe 'the strategy with these options' do
    let(:rsa) { OpenSSL::PKey::RSA.generate(2048) }
    let(:rsa_other) { OpenSSL::PKey::RSA.generate(2048) }
    let(:options) { described_class.harden!(base_options.deep_dup, web_domain: web_domain, env: env) }
    let(:app) do
      opts = options
      Rack::Builder.new do
        use Rack::Session::Cookie, secret: 'x' * 64, same_site: :lax
        use OmniAuth::Strategies::OpenIDConnect, **opts
        run ->(e) { [200, { 'content-type' => 'text/plain' }, [e['omniauth.auth'] ? "uid=#{e['omniauth.auth'].uid}" : 'plain']] }
      end
    end
    let(:rack) { Rack::MockRequest.new(app) }
    let(:claims) { { iss: 'https://site.example', aud: 'client-1', sub: '42', exp: 10.minutes.from_now.to_i, iat: Time.now.to_i } }
    let(:original_validation) { OmniAuth.config.request_validation_phase }

    around do |example|
      original = OmniAuth.config.request_validation_phase
      test_mode = OmniAuth.config.test_mode
      on_failure = OmniAuth.config.on_failure
      OmniAuth.config.request_validation_phase = ->(_env) {}
      OmniAuth.config.on_failure = ->(_env) { [401, { 'content-type' => 'text/plain' }, ['failed']] }
      OmniAuth.config.test_mode = false
      example.run
    ensure
      OmniAuth.config.request_validation_phase = original
      OmniAuth.config.test_mode = test_mode
      OmniAuth.config.on_failure = on_failure
    end

    before do
      jwk = JSON::JWK.new(rsa.public_key, kid: 'key-1', use: 'sig', alg: 'RS256')
      stub_request(:get, 'https://site.example/oauth/jwks').to_return(status: 200, body: { keys: [jwk] }.to_json, headers: { 'Content-Type' => 'application/json' })
      stub_request(:get, 'https://site.example/oauth/userinfo').to_return(status: 200, body: { sub: '42', preferred_username: 'ghost', email: 'g@example.com' }.to_json, headers: { 'Content-Type' => 'application/json' })
    end

    def id_token(extra = {}, key: rsa, alg: :RS256, nonce: @nonce)
      jwt = JSON::JWT.new(claims.merge(nonce: nonce).merge(extra))
      jwt.kid = 'key-1'
      jwt.sign(key, alg).to_s
    end

    # Starts the sign-in; the token endpoint answers with the given id_token builder (called with the nonce of the request).
    def sign_in_flow(token_builder: nil)
      start = rack.post("#{OmniAuth.config.path_prefix}/openid_connect")
      expect(start.status).to eq 302
      location = URI.parse(start.headers['location'])
      query = Rack::Utils.parse_query(location.query)
      @nonce = query['nonce']
      @query = query
      stub_request(:post, 'https://site.example/oauth/token').to_return do |request|
        form = Rack::Utils.parse_query(request.body)
        challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(form['code_verifier'].to_s), padding: false)
        next { status: 400, body: { error: 'invalid_grant' }.to_json, headers: { 'Content-Type' => 'application/json' } } unless form['code_verifier'] && challenge == query['code_challenge']

        token = token_builder ? token_builder.call : id_token
        { status: 200, body: { access_token: 'at', token_type: 'Bearer', id_token: token }.to_json, headers: { 'Content-Type' => 'application/json' } }
      end
      cookie = start.headers['set-cookie'].to_s.split(';').first
      [query, cookie]
    end

    # true when the sign-in was NOT completed (failure answer or an exception of the strategy, which Rails turns into an error page)
    def refused
      yield.body != 'uid=42'
    rescue
      true
    end

    def callback(query, cookie, state: query['state'])
      rack.get("/auth/oidc/callback?code=abc&state=#{state}", 'HTTP_COOKIE' => cookie)
    end

    it 'sends PKCE S256, state, nonce and the exact redirect address' do
      query, = sign_in_flow
      expect(query).to include('response_type' => 'code', 'client_id' => 'client-1', 'redirect_uri' => redirect, 'code_challenge_method' => 'S256')
      expect(query['code_challenge']).to match(/\A[A-Za-z0-9_-]{43}\z/)
      expect(query['state'].length).to be >= 16
      expect(query['nonce'].length).to be >= 16
      expect(query['scope']).to include('openid')
    end

    it 'signs in with a valid code and id_token (the PKCE verifier matches)' do
      query, cookie = sign_in_flow
      response = callback(query, cookie)
      expect([response.status, response.body]).to eq [200, 'uid=42']
    end

    it 'refuses a wrong or missing state' do
      query, cookie = sign_in_flow
      expect(refused { callback(query, cookie, state: 'tampered') }).to be true
      query, cookie = sign_in_flow
      expect(refused { rack.get('/auth/oidc/callback?code=abc', 'HTTP_COOKIE' => cookie) }).to be true
    end

    it 'refuses a second use of the callback in the same session (state is single use)' do
      query, cookie = sign_in_flow
      first = callback(query, cookie)
      expect(first.body).to eq 'uid=42'
      newer = first.headers['set-cookie'].to_s.split(';').first
      expect(refused { callback(query, newer) }).to be true
    end

    it 'refuses an id_token with another nonce' do
      query, cookie = sign_in_flow(token_builder: -> { id_token({}, nonce: 'other-nonce') })
      expect(refused { callback(query, cookie) }).to be(true)
    end

    it 'refuses an id_token without nonce' do
      query, cookie = sign_in_flow(token_builder: -> { id_token({ nonce: nil }) })
      expect(refused { callback(query, cookie) }).to be(true)
    end

    it 'refuses another issuer, another audience and an expired token' do
      [{ iss: 'https://evil.example' }, { aud: 'other-client' }, { exp: 1.minute.ago.to_i }].each do |bad|
        query, cookie = sign_in_flow(token_builder: -> { id_token(bad) })
        expect(refused { callback(query, cookie) }).to be(true), bad.inspect
      end
    end

    it 'refuses a token signed with another key' do
      query, cookie = sign_in_flow(token_builder: -> { id_token({}, key: rsa_other) })
      expect(refused { callback(query, cookie) }).to be(true)
    end

    it 'refuses an unsigned token (alg none) and an HS256 token made with the client secret (algorithm confusion)' do
      unsigned = lambda do
        enc = ->(h) { Base64.urlsafe_encode64(JSON.generate(h), padding: false) }
        "#{enc.call({ alg: 'none', typ: 'JWT' })}.#{enc.call(claims.merge(nonce: @nonce))}."
      end
      query, cookie = sign_in_flow(token_builder: unsigned)
      expect(refused { callback(query, cookie) }).to be(true)
      query, cookie = sign_in_flow(token_builder: -> { JSON::JWT.new(claims.merge(nonce: @nonce)).sign('client-secret-value', :HS256).to_s })
      expect(refused { callback(query, cookie) }).to be(true)
    end

    it 'refuses a token endpoint answer when the PKCE verifier does not fit (stub answers invalid_grant)' do
      query, cookie = sign_in_flow
      stub_request(:post, 'https://site.example/oauth/token').to_return(status: 400, body: { error: 'invalid_grant' }.to_json, headers: { 'Content-Type' => 'application/json' })
      expect(refused { callback(query, cookie) }).to be(true)
    end
  end
end
