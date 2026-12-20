# frozen_string_literal: true

require 'rails_helper'

# GhostNode: the gate as before_action of every controller (stage R1b).
RSpec.describe 'Ghostnode gate in requests', :ghostnode, type: :request do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  let(:site_url) { "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php" }
  let(:user) { ghostnode_user }
  let(:token) { Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: 'read write admin:read admin:write') }
  let(:headers) { { 'Authorization' => "Bearer #{token.token}" } }

  def post_status(text = 'hello')
    post '/api/v1/statuses', headers: headers, params: { status: text }
  end

  describe 'writing' do
    it 'works when the website says yes' do
      stub_open_site
      expect { post_status }.to change(Status, :count).by(1)
      expect(response).to have_http_status(200)
    end

    it 'is refused with 403 for a banned account and ends its tokens' do
      stub_site { |act, _b| act == 'gate.check' ? { 'ok' => false, 'reason' => 'banned', 'ttl' => 15 } : { 'ok' => true } }
      expect { post_status }.to_not change(Status, :count)
      expect(response).to have_http_status(403)
      expect(token.reload.revoked_at).to be_present
    end

    it 'is refused with 403 without revoking for a denial that is not about the account (maintenance)' do
      stub_site { |act, _b| act == 'gate.check' ? { 'ok' => false, 'reason' => 'maintenance', 'ttl' => 15 } : { 'ok' => true } }
      post_status
      expect(response).to have_http_status(403)
      expect(token.reload.revoked_at).to be_nil
    end

    it 'is refused with 503 when the website is down and nothing is known' do
      stub_request(:post, site_url).to_timeout
      expect { post_status }.to_not change(Status, :count)
      expect(response).to have_http_status(503)
      expect(response.headers['Retry-After']).to eq '30'
    end

    it 'keeps working for 5 minutes on the last positive answer and stops after that' do
      travel_to(Time.zone.parse('2026-12-20 12:00:00')) do
        stub_open_site
        post_status
        expect(response).to have_http_status(200)
        stub_request(:post, site_url).to_timeout
        travel 2.minutes
        RedisConnection.with { |r| r.del('ghostnode:siteapi:down_until') }
        post_status('two')
        expect(response).to have_http_status(200)
        travel 4.minutes
        RedisConnection.with { |r| r.del('ghostnode:siteapi:down_until') }
        post_status('three')
        expect(response).to have_http_status(503)
      end
    end

    it 'refuses an account without a GhostID identity (local password accounts)' do
      stub_open_site
      local = Fabricate(:user)
      local_token = Fabricate(:accessible_access_token, resource_owner_id: local.id, scopes: 'read write')
      post '/api/v1/statuses', headers: { 'Authorization' => "Bearer #{local_token.token}" }, params: { status: 'x' }
      expect(response).to have_http_status(403)
      expect(a_request(:post, site_url)).to_not have_been_made
    end
  end

  describe 'reading' do
    it 'continues while the website is down (timeline of an account that is logged in)' do
      stub_request(:post, site_url).to_timeout
      get '/api/v1/timelines/home', headers: headers
      expect(response).to have_http_status(200)
    end

    it 'is refused for a banned account when the website says so' do
      stub_site { |act, _b| act == 'gate.check' ? { 'ok' => false, 'reason' => 'banned', 'ttl' => 15 } : { 'ok' => true } }
      get '/api/v1/timelines/home', headers: headers
      expect(response).to have_http_status(403)
    end

    it 'needs no answer from the website for anonymous visitors' do
      stub_request(:post, site_url).to_timeout
      get '/api/v1/instance'
      expect(response).to have_http_status(200)
      expect(a_request(:post, site_url)).to_not have_been_made
    end
  end

  describe 'moderation and admin' do
    let(:user) { give_role(ghostnode_user, UserRole.find_by(name: 'Admin') || Fabricate(:user_role, name: 'Admin', permissions: UserRole::FLAGS[:administrator])) }

    it 'needs the moderation or the admin gate' do
      stub_open_site(gates: { moderate: { 'ok' => false, 'reason' => 'forbidden', 'ttl' => 15 }, admin: { 'ok' => false, 'reason' => 'forbidden', 'ttl' => 15 } })
      get '/api/v1/admin/accounts', headers: headers
      expect(response).to have_http_status(403)
    end

    it 'passes with the admin gate alone' do
      stub_open_site(gates: { moderate: { 'ok' => false, 'reason' => 'forbidden', 'ttl' => 15 } }, user: { 'level' => 'admin' })
      get '/api/v1/admin/accounts', headers: headers
      expect(response).to have_http_status(200)
    end

    it 'fails closed (503) when the website is down, even for reading' do
      stub_request(:post, site_url).to_timeout
      get '/api/v1/admin/accounts', headers: headers
      expect(response).to have_http_status(503)
    end

    it 'admin-only areas need the admin gate' do
      stub_open_site(gates: { admin: { 'ok' => false, 'reason' => 'twofa', 'ttl' => 15 } })
      get '/api/v1/admin/ip_blocks', headers: headers
      expect(response).to have_http_status(403)
    end
  end

  describe 'web sessions' do
    # a session created by the GhostID sign-in (the Warden hook marks it 'oidc')
    def sign_in_with_ghostid(user)
      allow(Ghostnode::Gate).to receive(:login_method_for).and_return('oidc')
      sign_in user
    end

    it 'lets a GhostID session through when the website says yes' do
      stub_open_site
      sign_in_with_ghostid user
      get '/settings/profile'
      expect(response).to have_http_status(200)
    end

    it 'refuses a banned account on web pages' do
      stub_site { |act, _b| act == 'gate.check' ? { 'ok' => false, 'reason' => 'banned', 'ttl' => 15 } : { 'ok' => true } }
      sign_in_with_ghostid user
      get '/settings/profile'
      expect(response).to have_http_status(403)
      expect(response.body).to_not include('<form')
    end

    it 'lets a signed-in user sign out even when refused' do
      stub_request(:post, site_url).to_timeout
      sign_in user
      delete '/auth/sign_out'
      expect(response).to have_http_status(:redirect)
    end
  end

  describe 'password sign-in and emergency access' do
    let(:password) { 'emergency-test-password' }
    let(:otp_user) { Fabricate(:user, password: password, otp_required_for_login: true, otp_secret: User.generate_otp_secret) }

    def password_sign_in(account_user, otp: true)
      post '/auth/sign_in', params: { user: { email: account_user.email, password: password } }
      post '/auth/sign_in', params: { user: { otp_attempt: account_user.current_otp } } if otp
    end

    it 'refuses and ends a password session of a GhostID account (no way around the GhostID sign-in)' do
      stub_open_site
      linked = Fabricate(:user, password: password)
      Identity.create!(user: linked, provider: 'openid_connect', uid: '42')
      password_sign_in(linked, otp: false)
      get '/settings/profile'
      expect(response).to have_http_status(403)
      expect(response.body).to_not include('<form')
      expect(linked.session_activations.count).to eq 0
      get '/settings/profile'
      expect(response).to redirect_to('/auth/sign_in') # session ended
    end

    it 'refuses a password session of an emergency account without local 2FA' do
      stub_open_site
      plain = Fabricate(:user, password: password)
      ClimateControl.modify(GHOSTNODE_EMERGENCY_USER_IDS: plain.id.to_s) do
        password_sign_in(plain, otp: false)
        get '/settings/profile'
        expect(response).to have_http_status(403)
      end
    end

    it 'lets the emergency account (root list + local 2FA) in with password and 2FA while the website is down, also into admin, and audits it' do
      stub_request(:post, site_url).to_timeout
      give_role(otp_user, UserRole.find_by(name: 'Owner') || Fabricate(:user_role, name: 'Owner', permissions: UserRole::FLAGS[:administrator]))
      ClimateControl.modify(GHOSTNODE_EMERGENCY_USER_IDS: "7, #{otp_user.id}") do
        password_sign_in(otp_user)
        expect(response).to have_http_status(:redirect)
        get '/settings/profile'
        expect(response).to have_http_status(200)
        get '/admin/settings/branding'
        expect(response).to have_http_status(200)
        expect(Ghostnode::AuditWorker.jobs.map { |j| j['args'].first['action'] }).to include('gate.emergency')
        expect(Ghostnode::Gate.adult?(otp_user.account)).to be false # 18+ never opens without the website
      end
    end

    it 'lets the website decide for an emergency account with GhostID while the website answers' do
      stub_open_site(gates: { admin: { 'ok' => false, 'reason' => 'forbidden', 'ttl' => 15 } })
      Identity.create!(user: otp_user, provider: 'openid_connect', uid: '42')
      give_role(otp_user, UserRole.find_by(name: 'Owner') || Fabricate(:user_role, name: 'Owner', permissions: UserRole::FLAGS[:administrator]))
      ClimateControl.modify(GHOSTNODE_EMERGENCY_USER_IDS: otp_user.id.to_s) do
        password_sign_in(otp_user)
        get '/admin/settings/branding'
        expect(response).to have_http_status(403)
        get '/settings/profile'
        expect(response).to have_http_status(200)
      end
    end

    it 'lets an emergency account with GhostID into admin while the website is down (GhostID session), audited' do
      Identity.create!(user: otp_user, provider: 'openid_connect', uid: '42')
      give_role(otp_user, UserRole.find_by(name: 'Owner') || Fabricate(:user_role, name: 'Owner', permissions: UserRole::FLAGS[:administrator]))
      stub_request(:post, site_url).to_timeout
      ClimateControl.modify(GHOSTNODE_EMERGENCY_USER_IDS: otp_user.id.to_s) do
        allow(Ghostnode::Gate).to receive(:login_method_for).and_return('oidc')
        sign_in otp_user
        get '/admin/settings/branding'
        expect(response).to have_http_status(200)
        expect(Ghostnode::AuditWorker.jobs.map { |j| j['args'].first['action'] }).to eq ['gate.emergency'] # once per 10 minutes
        get '/admin/settings/branding'
        expect(Ghostnode::AuditWorker.jobs.size).to eq 1
      end
    end

    it 'gives nobody else the emergency pass while the website is down' do
      stub_request(:post, site_url).to_timeout
      give_role(user, UserRole.find_by(name: 'Owner') || Fabricate(:user_role, name: 'Owner', permissions: UserRole::FLAGS[:administrator]))
      allow(Ghostnode::Gate).to receive(:login_method_for).and_return('oidc')
      sign_in user
      get '/admin/settings/branding'
      expect(response).to have_http_status(503)
    end

    it 'keeps local sign-up closed on the web and in the API' do
      stub_open_site
      get '/auth/sign_up'
      expect(response).to have_http_status(403)
      app_token = Fabricate(:accessible_access_token, resource_owner_id: nil, scopes: 'read write')
      post '/api/v1/accounts', headers: { 'Authorization' => "Bearer #{app_token.token}" },
                               params: { username: 'newbie', email: 'newbie@example.com', password: '12345678', agreement: 'true', locale: 'de' }
      expect(response).to have_http_status(403)
    end
  end

  describe 'switched off' do
    it 'behaves like upstream (no call to the website)' do
      ClimateControl.modify(GHOSTNODE_GATE: nil) do
        stub_request(:post, site_url).to_timeout
        expect { post_status }.to change(Status, :count).by(1)
        expect(a_request(:post, site_url)).to_not have_been_made
      end
    end
  end
end
