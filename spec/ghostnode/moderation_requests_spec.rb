# frozen_string_literal: true

require 'rails_helper'

# GhostNode: admin and moderation areas follow the website's rights (stage R5a).
RSpec.describe 'Ghostnode moderation areas', :ghostnode, type: :request do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  let(:site_url) { "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php" }
  let(:no_admin) { { admin: { 'ok' => false, 'reason' => 'forbidden', 'ttl' => 15 } } }
  let(:user) { ghostnode_user(sub: '42') }

  # website state of a moderator: level, rights and the matching local role (what the sign-in sync does)
  def as_site_user(level: '', perms: [], admin: false)
    stub_open_site(gates: admin ? {} : no_admin, perms: perms, user: { 'level' => level, 'perms' => %w(social.access) + perms })
    key = Ghostnode::Roles.key_for({ 'found' => true, 'active' => true, 'twofa_ok' => true, 'level' => level, 'perms' => perms })
    give_role(user, Ghostnode::Roles.role_for(key)) if key
    token = Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: 'read write admin:read admin:write')
    { 'Authorization' => "Bearer #{token.token}" }
  end

  describe 'Gate.area_for' do
    {
      'admin/reports' => 'moderate', 'admin/accounts' => 'moderate', 'admin/action_logs' => 'moderate', 'admin/dashboard' => 'moderate',
      'api/v1/admin/reports' => 'moderate', 'api/v1/admin/accounts' => 'moderate',
      'admin/domain_blocks' => 'federation', 'admin/domain_allows' => 'federation', 'admin/relays' => 'federation',
      'admin/instances' => 'federation', 'admin/instances/moderation_notes' => 'federation', 'api/v1/admin/domain_blocks' => 'federation',
      'api/v1/admin/domain_allows' => 'federation', 'ghostnode/server_stages' => 'federation',
      'admin/settings/branding' => 'admin', 'admin/roles' => 'admin', 'admin/webhooks' => 'admin', 'admin/rules' => 'admin',
      'admin/announcements' => 'admin', 'admin/ip_blocks' => 'admin', 'api/v1/admin/ip_blocks' => 'admin', 'admin/custom_emojis' => 'admin'
    }.each do |path, area|
      it "needs #{area} for #{path}" do
        expect(Ghostnode::Gate.area_for(path, 'GET')).to eq area
      end
    end

    it 'keeps writing and reading outside the admin areas' do
      expect(Ghostnode::Gate.area_for('api/v1/statuses', 'POST')).to eq 'write'
      expect(Ghostnode::Gate.area_for('api/v1/timelines/home', 'GET')).to eq 'access'
    end
  end

  describe 'API' do
    it 'lets social.moderate use reports and account actions, but not federation or settings' do
      headers = as_site_user(perms: ['social.moderate'])
      get '/api/v1/admin/reports', headers: headers
      expect(response).to have_http_status(200)
      get '/api/v1/admin/domain_blocks', headers: headers
      expect(response).to have_http_status(403)
      get '/api/v1/admin/ip_blocks', headers: headers
      expect(response).to have_http_status(403)
    end

    it 'lets federation.moderate use domain blocks and allows, but not reports' do
      headers = as_site_user(perms: ['federation.moderate'])
      get '/api/v1/admin/domain_blocks', headers: headers
      expect(response).to have_http_status(200)
      get '/api/v1/admin/domain_allows', headers: headers
      expect(response).to have_http_status(200)
      get '/api/v1/admin/reports', headers: headers
      expect(response).to have_http_status(403)
    end

    it 'lets both rights together use both areas, but still not settings' do
      headers = as_site_user(perms: %w(social.moderate federation.moderate))
      get '/api/v1/admin/reports', headers: headers
      expect(response).to have_http_status(200)
      get '/api/v1/admin/domain_blocks', headers: headers
      expect(response).to have_http_status(200)
      get '/api/v1/admin/ip_blocks', headers: headers
      expect(response).to have_http_status(403)
    end

    it 'lets an admin of the website (level admin) use every area' do
      headers = as_site_user(level: 'admin', admin: true)
      %w(reports domain_blocks ip_blocks).each do |area|
        get "/api/v1/admin/#{area}", headers: headers
        expect(response).to have_http_status(200), "#{area}: #{response.status}"
      end
    end

    it 'refuses a moderator whose right was taken away on the website even if the local role is still there (live check)' do
      headers = as_site_user(perms: ['social.moderate'])
      stub_open_site(gates: no_admin, perms: [], user: { 'perms' => ['social.access'] })
      Ghostnode::Gate.invalidate_user('42')
      get '/api/v1/admin/reports', headers: headers
      expect(response).to have_http_status(403)
    end

    it 'asks the website again before it lets a federation moderator in (perm.check is live)' do
      headers = as_site_user(perms: ['federation.moderate'])
      get '/api/v1/admin/domain_blocks', headers: headers
      expect(a_request(:post, site_url).with { |r| JSON.parse(r.body)['act'] == 'perm.check' && JSON.parse(r.body)['perm'] == 'federation.moderate' }).to have_been_made.at_least_once
    end

    it 'fails closed (503) when the website is silent' do
      headers = as_site_user(perms: ['social.moderate'])
      Rails.cache.clear
      RedisConnection.with { |r| r.keys('ghostnode:gate:*').each { |k| r.del(k) } }
      stub_request(:post, site_url).to_timeout
      get '/api/v1/admin/reports', headers: headers
      expect(response).to have_http_status(503)
    end
  end

  describe 'web admin pages' do
    def sign_in_with_ghostid(account_user)
      allow(Ghostnode::Gate).to receive(:login_method_for).and_return('oidc')
      sign_in account_user
    end

    it 'shows the reports to social.moderate and relays to federation.moderate only' do
      as_site_user(perms: ['social.moderate'])
      sign_in_with_ghostid user
      get '/admin/reports'
      expect(response).to have_http_status(200)
      get '/admin/relays'
      expect(response).to have_http_status(403)
      get '/admin/settings/branding'
      expect(response).to have_http_status(403)
    end

    it 'shows the relays to federation.moderate' do
      as_site_user(perms: ['federation.moderate'])
      sign_in_with_ghostid user
      get '/admin/relays'
      expect(response).to have_http_status(200)
      get '/admin/reports'
      expect(response).to have_http_status(403)
    end

    it 'gives a GhostID account its role at the sign-in (fresh answer from the website)' do
      stub_open_site(perms: ['social.moderate'], user: { 'perms' => %w(social.access social.moderate) })
      sign_in_with_ghostid user
      get '/settings/profile' # the sign-in hook runs on the first request
      expect(user.reload.role&.name).to eq 'GhostNode Moderation'
    end

    it 'shows a hint instead of the role form for a GhostID account and for the managed roles' do
      admin = ghostnode_user(sub: '7')
      stub_open_site(user: { 'level' => 'admin' })
      give_role(admin, Ghostnode::Roles.role_for('admin'))
      sign_in_with_ghostid admin
      get "/admin/users/#{user.id}/role"
      expect(response).to redirect_to(admin_account_path(user.account_id))
      expect(flash[:alert]).to eq I18n.t('ghostnode.roles.managed_hint')
      patch "/admin/users/#{user.id}/role", params: { user: { role_id: Ghostnode::Roles.role_for('owner').id } }
      expect(response).to redirect_to(admin_account_path(user.account_id))
      expect(user.reload.role_id).to be_nil
      get "/admin/roles/#{Ghostnode::Roles.role_for('moderation').id}/edit"
      expect(response).to redirect_to(admin_roles_path)
      expect(flash[:alert]).to eq I18n.t('ghostnode.roles.managed_hint')
    end
  end

  describe 'sessions and the reason "unknown"' do
    it 'ends the sessions for an explicit ban' do
      stub_site { |act, _b| act == 'gate.check' ? { 'ok' => false, 'reason' => 'banned', 'ttl' => 15 } : { 'ok' => true } }
      token = Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: 'read write')
      get '/api/v1/timelines/home', headers: { 'Authorization' => "Bearer #{token.token}" }
      expect(response).to have_http_status(403)
      expect(token.reload.revoked_at).to be_present
    end

    it 'denies but keeps the sessions when the website cannot tell ("unknown", e.g. an error on its side)' do
      stub_site { |act, _b| act == 'gate.check' ? { 'ok' => false, 'reason' => 'unknown', 'ttl' => 15 } : { 'ok' => true } }
      token = Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: 'read write')
      session = Fabricate(:session_activation, user: user)
      get '/api/v1/timelines/home', headers: { 'Authorization' => "Bearer #{token.token}" }
      expect(response).to have_http_status(403)
      expect(token.reload.revoked_at).to be_nil
      expect(SessionActivation.exists?(session.id)).to be true
    end
  end

  describe '/sidekiq and /pghero' do
    let(:admin_role) { Ghostnode::Roles.role_for('admin') }

    def mount_ok?(account_user)
      Ghostnode::Gate.devops_allowed?(account_user)
    end

    it 'lets an admin of the website in' do
      stub_open_site
      give_role(user, admin_role)
      expect(mount_ok?(user)).to be true
    end

    it 'refuses a local admin role when the website says no admin' do
      stub_open_site(gates: no_admin)
      give_role(user, admin_role)
      expect(mount_ok?(user)).to be false
    end

    it 'refuses without the local role, even if the website would say admin' do
      stub_open_site
      expect(mount_ok?(user)).to be false
    end

    it 'fails closed when the website is unreachable' do
      give_role(user, admin_role)
      stub_request(:post, site_url).to_timeout
      expect(mount_ok?(user)).to be false
    end

    it 'lets only an emergency account (with 2FA) in while the website is unreachable, audited' do
      otp_user = Fabricate(:user, otp_required_for_login: true, otp_secret: User.generate_otp_secret)
      give_role(otp_user, admin_role)
      stub_request(:post, site_url).to_timeout
      ClimateControl.modify(GHOSTNODE_EMERGENCY_USER_IDS: otp_user.id.to_s) do
        expect(mount_ok?(otp_user)).to be true
      end
      expect(Ghostnode::AuditWorker.jobs.map { |j| j['args'].first['action'] }).to include('gate.emergency')
      expect(mount_ok?(otp_user)).to be false
    end

    it 'opens only for a GhostID session, never for a local password session of the same admin' do
      stub_open_site
      give_role(user, admin_role)
      sign_in user # local password session ('local' mark)
      get '/sidekiq'
      expect(response.status).to be_in([403, 404]) # not mounted; the catch-all route then ends the local session
      sign_in user
      get '/pghero'
      expect(response.status).to be_in([403, 404])
    end

    it 'opens for a GhostID session of an admin of the website, audited' do
      stub_open_site(user: { 'level' => 'admin' }) # the sign-in sync keeps the admin role
      give_role(user, admin_role)
      allow(Ghostnode::Gate).to receive(:login_method_for).and_return('oidc')
      sign_in user
      get '/sidekiq'
      expect(response).to have_http_status(200)
      expect(Ghostnode::AuditWorker.jobs.map { |j| j['args'].first['action'] }).to include('gate.devops')
    end

    it 'is bound to the routes (no mount without the check)' do
      stub_open_site(gates: no_admin)
      give_role(user, admin_role)
      allow(Ghostnode::Gate).to receive(:login_method_for).and_return('oidc')
      sign_in user
      get '/sidekiq'
      expect(response).to have_http_status(404)
      get '/pghero'
      expect(response).to have_http_status(404)
    end
  end
end
