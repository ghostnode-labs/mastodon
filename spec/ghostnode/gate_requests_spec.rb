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
    let(:user) { ghostnode_user.tap { |u| u.update!(role: UserRole.find_by(name: 'Admin') || Fabricate(:user_role, name: 'Admin', permissions: UserRole::FLAGS[:administrator])) } }

    it 'needs the moderation or the admin gate' do
      stub_open_site(gates: { moderate: { 'ok' => false, 'reason' => 'forbidden', 'ttl' => 15 }, admin: { 'ok' => false, 'reason' => 'forbidden', 'ttl' => 15 } })
      get '/api/v1/admin/accounts', headers: headers
      expect(response).to have_http_status(403)
    end

    it 'passes with the admin gate alone' do
      stub_open_site(gates: { moderate: { 'ok' => false, 'reason' => 'forbidden', 'ttl' => 15 } })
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
    it 'refuses a banned account on web pages' do
      stub_site { |act, _b| act == 'gate.check' ? { 'ok' => false, 'reason' => 'banned', 'ttl' => 15 } : { 'ok' => true } }
      sign_in user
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
