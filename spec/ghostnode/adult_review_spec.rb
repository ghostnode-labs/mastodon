# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

# GhostNode (stage R5b, Opus review): further leak tests - embeds, hidden associations (polls, media), webhooks, the outgoing check
# point with oversized bodies, albums (R4) and the wording of the compose switch (never in the public bundle). WebMock only.
RSpec.describe 'Ghostnode marked posts: review', :ghostnode, type: :request do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  let(:author) { ghostnode_user(sub: '42') }
  let(:viewer) { ghostnode_user(sub: '43') }
  let(:marker) { 'MARKEDREVIEWTEXT' }
  let!(:open_post) { Fabricate(:status, account: author.account, text: 'plain review post', visibility: :public) }
  let!(:marked_post) { mark(Fabricate(:status, account: author.account, text: marker, visibility: :public)) }
  let(:viewer_token) { Fabricate(:accessible_access_token, resource_owner_id: viewer.id, scopes: 'read write follow') }
  let(:viewer_headers) { { 'Authorization' => "Bearer #{viewer_token.token}" } }

  def mark(status)
    status.update_columns(adult_mark: true, sensitive: true)
    status.tap(&:reload)
  end

  def stub_viewer_site(adult_subs: [])
    stub_site do |act, body|
      case act
      when 'gate.check'
        ok = body['area'] != 'adult' || adult_subs.include?(body['sub'])
        { 'ok' => ok, 'reason' => ok ? '' : 'denied', 'ttl' => 0 }
      when 'state.get' then { 'ok' => true, 'maintenance' => false, 'panic' => false, 'adult_off' => false, 'version' => 1 }
      when 'user.get' then { 'ok' => true, 'found' => true, 'active' => true, 'banned' => false, 'deleted' => false, 'username' => 'u', 'roles' => [], 'perms' => [], 'twofa_ok' => true }
      when 'perm.check' then { 'ok' => false }
      when 'audit.write' then { 'ok' => true, 'id' => 1 }
      else { 'ok' => false, 'error' => 'unknown_act' }
      end
    end
    Ghostnode::Gate.invalidate_all
  end

  def sign_in_with_ghostid(user)
    allow(Ghostnode::Gate).to receive(:login_method_for).and_return('oidc')
    sign_in user
  end

  describe 'embeds' do
    it 'never shows a marked post in an embed, not even to a signed-in person behind the gate (the answer is cached publicly)' do
      stub_viewer_site(adult_subs: %w(42 43))
      sign_in_with_ghostid(viewer)
      get "/@#{author.account.username}/#{marked_post.id}/embed"
      expect(response).to have_http_status(404)
      expect(response.body).to_not include(marker)
    end
  end

  describe 'hidden associations answer 404, never an error page' do
    before { stub_viewer_site(adult_subs: ['42']) }

    it 'for the poll of a marked post' do
      poll = Fabricate(:poll, status: marked_post, account: author.account)
      get "/api/v1/polls/#{poll.id}", headers: viewer_headers
      expect(response).to have_http_status(404)
      post "/api/v1/polls/#{poll.id}/votes", headers: viewer_headers, params: { choices: ['0'] }
      expect(response).to have_http_status(404)
    end

    it 'for the media page of a marked post' do
      media = Fabricate(:media_attachment, account: author.account, status: marked_post, shortcode: 'reviewshortcode1')
      sign_in_with_ghostid(viewer)
      get "/media/#{media.shortcode}"
      expect(response).to have_http_status(404)
    end
  end

  describe 'webhooks' do
    it 'sends no marked post to a webhook receiver (report.created)' do
      webhook = Fabricate(:webhook, events: ['report.created'], url: 'https://hooks.example/in')
      report = Fabricate(:report, target_account: author.account, status_ids: [open_post.id, marked_post.id])
      allow(Webhooks::DeliveryWorker).to receive(:perform_async)
      WebhookService.new.call('report.created', report)
      expect(Webhooks::DeliveryWorker).to have_received(:perform_async) do |id, body|
        expect(id).to eq webhook.id
        expect(body).to include(open_post.id.to_s)
        expect(body).to_not include(marker)
        expect(body).to_not include(marked_post.id.to_s)
      end
    end
  end

  describe 'the outgoing check point' do
    let(:marked_uri) { ActivityPub::TagManager.instance.uri_for(marked_post) }

    it 'drops a body it cannot read completely (more than 2000 addresses) - fail closed' do
      many = Array.new(2_100) { |i| "https://remote.example/users/u#{i}" }
      expect(Ghostnode::AdultFederation.blocked?({ 'type' => 'Create', 'cc' => many }.to_json)).to be true
    end

    it 'drops a body nested too deep to check' do
      deep = (1..12).reduce(marked_uri) { |inner, _| { 'x' => inner } }
      expect(Ghostnode::AdultFederation.blocked?({ 'type' => 'Create', 'object' => deep }.to_json)).to be true
    end

    it 'lets a normal body with a few addresses through and blocks one that names a marked post' do
      body = { 'type' => 'Create', 'to' => ['https://www.w3.org/ns/activitystreams#Public'], 'object' => { 'id' => ActivityPub::TagManager.instance.uri_for(open_post) } }
      expect(Ghostnode::AdultFederation.blocked?(body.to_json)).to be false
      body['object']['inReplyTo'] = "#{marked_uri}/activity"
      expect(Ghostnode::AdultFederation.blocked?(body.to_json)).to be true
    end
  end

  describe 'albums (R4)' do
    let!(:image_post) { Fabricate(:status, account: author.account, text: 'image', visibility: :public) }
    let!(:album) { GhostAlbum.create!(account: author.account, title: 'Mixed', visibility: :public) }
    let!(:marked_album) { GhostAlbum.create!(account: author.account, title: 'Only marked', visibility: :public) }

    before do
      album.items.create!(status_id: image_post.id, position: 0)
      album.items.create!(status_id: marked_post.id, position: 1)
      marked_album.items.create!(status_id: marked_post.id, position: 0)
    end

    it 'shows marked posts of an album only behind the gate, also outside a request' do
      stub_viewer_site(adult_subs: ['42'])
      expect(album.statuses_for(viewer.account).map(&:id)).to eq [image_post.id]
      expect(album.statuses_for(author.account).map(&:id)).to eq [image_post.id, marked_post.id]
      expect(album.federable_statuses.map(&:id)).to eq [image_post.id]
    end

    it 'hides an album with only marked posts from people without the gate and from other servers' do
      stub_viewer_site(adult_subs: ['42'])
      get "/api/v1/ghost_albums/#{marked_album.id}", headers: viewer_headers
      expect(response).to have_http_status(404)
      get "/api/v1/accounts/#{author.account_id}/ghost_albums", headers: viewer_headers
      expect(response.body).to include(album.title)
      expect(response.body).to_not include(marked_album.title)
      ClimateControl.modify(AUTHORIZED_FETCH: 'false') do
        get ap_account_ghost_albums_path(author.account_id)
        expect(response).to have_http_status(200)
        expect(response.body).to include("/albums/#{album.id}")
        expect(response.body).to_not include("/albums/#{marked_album.id}")
        get ap_account_ghost_album_path(author.account_id, marked_album.id)
        expect(response).to have_http_status(404)
      end
    end

    it 'shows the album with only marked posts behind the gate' do
      stub_viewer_site(adult_subs: %w(42 43))
      get "/api/v1/ghost_albums/#{marked_album.id}", headers: viewer_headers
      expect(response).to have_http_status(200)
      expect(response.parsed_body['status_ids']).to eq [marked_post.id.to_s]
    end

    it 'keeps marked posts in the album when the owner saves it without the gate' do
      stub_viewer_site(adult_subs: [])
      owner_token = Fabricate(:accessible_access_token, resource_owner_id: author.id, scopes: 'read write')
      put "/api/v1/ghost_albums/#{album.id}", headers: { 'Authorization' => "Bearer #{owner_token.token}" }, params: { status_ids: [image_post.id.to_s] }
      expect(response).to have_http_status(200)
      expect(album.items.reload.pluck(:status_id)).to eq [image_post.id, marked_post.id]
    end
  end

  describe 'wording of the compose switch' do
    it 'is not part of the public locale files of the web app' do
      Rails.root.glob('app/javascript/mastodon/locales/*.json').each do |file|
        expect(JSON.parse(File.read(file)).keys.grep(/\Aghostnode\.adult/)).to be_empty, file
      end
    end

    it 'comes with the initial state only behind the gate' do
      stub_viewer_site(adult_subs: ['42'])
      without_gate = InitialStateSerializer.new(InitialStatePresenter.new(settings: {}, token: nil, current_account: viewer.account)).as_json
      expect(without_gate[:meta] || without_gate['meta']).to_not have_key(:ghostnode_adult)
      with_gate = InitialStateSerializer.new(InitialStatePresenter.new(settings: {}, token: nil, current_account: author.account)).as_json
      expect((with_gate[:meta] || with_gate['meta'])[:ghostnode_adult]).to include(:switch, :hint, :report_reason, :report_reason_description)
    end
  end

  describe 'search index' do
    it 'keeps searchable_by public (the index importer calls it) and empty for marked posts' do
      expect(Status.public_method_defined?(:searchable_by)).to be true
      expect(marked_post.searchable_by).to eq []
      expect(open_post.searchable_by).to include(author.account_id)
    end
  end

  describe 'notifications pushed to the streaming API' do
    it 'renders a report as the recipient sees it (own category only behind the gate)' do
      stub_viewer_site(adult_subs: ['42'])
      report = Report.new(account: author.account, target_account: Fabricate(:account))
      report.save(validate: false)
      report.update_columns(category: Report.categories[:ghostnode_unmarked_sensitive])
      spy = instance_double(Redis, publish: 1, exists?: true)
      service = NotifyService.new
      allow(service).to receive(:redis).and_return(spy)
      service.call(viewer.account, :'admin.report', report)
      expect(spy).to have_received(:publish) do |_channel, message|
        expect(message).to_not include('ghostnode_unmarked_sensitive')
      end
    end
  end
end
