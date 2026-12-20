# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

# GhostNode fork, stage R4: albums - model rules, web API, ActivityPub collection, actor announcement.
RSpec.describe 'GhostNode photo albums', type: :request do
  let(:owner) { Fabricate(:account) }
  let(:viewer_user) { Fabricate(:user) }
  let(:viewer) { viewer_user.account }
  let!(:public_post) { photo_post(owner, :public, 'public') }
  let!(:unlisted_post) { photo_post(owner, :unlisted, 'unlisted') }
  let!(:private_post) { photo_post(owner, :private, 'private') }

  def photo_post(account, visibility, text)
    status = Fabricate(:status, account: account, visibility: visibility, text: text)
    Fabricate(:media_attachment, account: account, status: status)
    status
  end

  def make_album(visibility: :public, posts: [public_post, unlisted_post, private_post])
    album = GhostAlbum.create!(account: owner, title: 'Reise', description: "Zeile 1\nZeile <2>", visibility: visibility)
    album.replace_statuses!(posts.map(&:id))
    album
  end

  def token_headers(user, scopes)
    { 'Authorization' => "Bearer #{Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: scopes).token}" }
  end

  describe GhostAlbum do
    it 'keeps the order of the posts and ignores foreign, boosted and direct posts' do
      foreign = photo_post(Fabricate(:account), :public, 'foreign')
      direct = Fabricate(:status, account: owner, visibility: :direct)
      boost = Fabricate(:status, account: owner, reblog: public_post)
      album = make_album(posts: [])

      album.replace_statuses!([unlisted_post.id, foreign.id, public_post.id, direct.id, boost.id, unlisted_post.id])

      expect(album.items.reload.map(&:status_id)).to eq [unlisted_post.id, public_post.id]
      album.replace_statuses!([public_post.id])
      expect(album.items.reload.map(&:status_id)).to eq [public_post.id]
    end

    it 'validates title and description length' do
      expect(described_class.new(account: owner, title: '')).to_not be_valid
      expect(described_class.new(account: owner, title: 'x' * 121)).to_not be_valid
      expect(described_class.new(account: owner, title: 'ok', description: 'y' * 1001)).to_not be_valid
      expect(described_class.new(account: owner, title: 'ok', visibility: 'direct')).to_not be_valid
    end

    it 'shows a private post in a public album only to the people who may see the post' do
      album = make_album

      expect(album.statuses_for(nil).map(&:id)).to eq [public_post.id, unlisted_post.id]
      expect(album.statuses_for(viewer).map(&:id)).to eq [public_post.id, unlisted_post.id]
      viewer.follow!(owner)
      expect(album.statuses_for(viewer).map(&:id)).to eq [public_post.id, unlisted_post.id, private_post.id]
      expect(album.statuses_for(owner).map(&:id)).to eq [public_post.id, unlisted_post.id, private_post.id]
    end

    it 'hides a private album from everyone except the owner and the followers' do
      album = make_album(visibility: :private)

      expect(album.visible_to?(nil)).to be false
      expect(album.visible_to?(viewer)).to be false
      expect(album.visible_to?(owner)).to be true
      viewer.follow!(owner)
      expect(album.visible_to?(viewer)).to be true
    end

    it 'never lists private posts in the federable list, also not for a public album' do
      album = make_album

      expect(album.federable_statuses.map(&:id)).to eq [public_post.id, unlisted_post.id]
      expect(make_album(visibility: :private).federable_statuses).to be_empty
    end

    it 'loses its posts when the post is deleted for good' do
      album = make_album
      expect { public_post.destroy! }.to change { album.items.reload.count }.by(-1)
    end

    it 'is removed with the account' do
      make_album
      expect { DeleteAccountService.new.call(owner, reserve_username: false, skip_side_effects: true) }.to change(described_class, :count).by(-1)
    end

    it 'limits the albums per account' do
      stub_const('GhostAlbum::MAX_PER_ACCOUNT', 1)
      make_album
      expect(described_class.new(account: owner, title: 'zwei')).to_not be_valid
    end
  end

  describe 'web API' do
    let(:owner_user) { Fabricate(:user, account: owner) }
    let(:write) { token_headers(owner_user, 'read write') }

    it 'creates, changes and sorts an album, and refuses other people' do
      post '/api/v1/ghost_albums', headers: write, params: { title: 'Mein Album', description: 'Schön', visibility: 'unlisted', status_ids: [unlisted_post.id, public_post.id] }
      expect(response).to have_http_status(200)
      body = response.parsed_body
      expect(body).to include(title: 'Mein Album', visibility: 'unlisted', status_ids: [unlisted_post.id.to_s, public_post.id.to_s], item_count: 2)

      put "/api/v1/ghost_albums/#{body[:id]}", headers: write, params: { title: 'Neu', status_ids: [public_post.id, unlisted_post.id] }
      expect(response.parsed_body).to include(title: 'Neu', status_ids: [public_post.id.to_s, unlisted_post.id.to_s])

      put "/api/v1/ghost_albums/#{body[:id]}", headers: token_headers(viewer_user, 'read write'), params: { title: 'Fremd' }
      expect(response).to have_http_status(403)
      delete "/api/v1/ghost_albums/#{body[:id]}", headers: token_headers(viewer_user, 'read write')
      expect(response).to have_http_status(403)

      delete "/api/v1/ghost_albums/#{body[:id]}", headers: write
      expect(response).to have_http_status(200)
      expect(GhostAlbum.count).to eq 0
    end

    it 'treats a status_ids value that is no list as an empty list instead of failing' do
      post '/api/v1/ghost_albums', headers: write, params: { title: 'Leer', status_ids: { a: public_post.id } }
      expect(response).to have_http_status(200)
      expect(response.parsed_body).to include(item_count: 0)
    end

    it 'needs a token with write scope and rejects a bad title' do
      post '/api/v1/ghost_albums', params: { title: 'x' }
      expect(response).to have_http_status(401)
      post '/api/v1/ghost_albums', headers: token_headers(owner_user, 'read'), params: { title: 'x' }
      expect(response).to have_http_status(403)
      post '/api/v1/ghost_albums', headers: write, params: { title: '' }
      expect(response).to have_http_status(422)
    end

    it 'answers 404 for a private album of somebody else, with no hint that it exists' do
      album = make_album(visibility: :private)
      get "/api/v1/ghost_albums/#{album.id}", headers: token_headers(viewer_user, 'read')
      expect(response).to have_http_status(404)
      get "/api/v1/ghost_albums/#{album.id}/statuses"
      expect(response).to have_http_status(404)
      get "/api/v1/accounts/#{owner.id}/ghost_albums", headers: token_headers(viewer_user, 'read')
      expect(response.parsed_body).to eq []
    end

    it 'lists the posts in order and without the private post for strangers' do
      album = make_album
      get "/api/v1/ghost_albums/#{album.id}/statuses"
      expect(response.parsed_body.pluck(:id)).to eq [public_post.id.to_s, unlisted_post.id.to_s]
      get "/api/v1/ghost_albums/#{album.id}", headers: token_headers(viewer_user, 'read')
      expect(response.parsed_body).to include(item_count: 2)
      expect(response.parsed_body[:cover_url]).to be_present
    end

    it 'does not list unlisted albums to other people but opens them by address' do
      album = make_album(visibility: :unlisted)
      get "/api/v1/accounts/#{owner.id}/ghost_albums"
      expect(response.parsed_body).to eq []
      get "/api/v1/ghost_albums/#{album.id}"
      expect(response).to have_http_status(200)
    end
  end

  describe 'ActivityPub collection' do
    around { |example| ClimateControl.modify(AUTHORIZED_FETCH: 'false') { example.run } }

    it 'serves a public album as OrderedCollection with public and unlisted posts only' do
      album = make_album
      get ap_account_ghost_album_path(owner.id, album.id), headers: nil

      expect(response).to have_http_status(200)
      expect(response.media_type).to eq 'application/activity+json'
      body = response.parsed_body
      expect(body).to include(type: 'OrderedCollection', name: 'Reise', totalItems: 2)
      expect(body[:orderedItems]).to eq [ActivityPub::TagManager.instance.uri_for(public_post), ActivityPub::TagManager.instance.uri_for(unlisted_post)]
      expect(body[:summary]).to eq '<p>Zeile 1<br>Zeile &lt;2&gt;</p>'
      expect(response.body).to_not include('private')
    end

    it 'serves nothing of a private album' do
      album = make_album(visibility: :private)
      get ap_account_ghost_album_path(owner.id, album.id)
      expect(response).to have_http_status(404)
    end

    it 'pages big albums' do
      stub_const('ActivityPub::GhostAlbumsController::PER_PAGE', 1)
      album = make_album
      get ap_account_ghost_album_path(owner.id, album.id)
      expect(response.parsed_body).to include(type: 'OrderedCollection', totalItems: 2, first: ap_account_ghost_album_url(owner.id, album.id, page: 1))
      expect(response.parsed_body).to_not have_key(:orderedItems)

      get ap_account_ghost_album_path(owner.id, album.id, page: 2)
      expect(response.parsed_body).to include(type: 'OrderedCollectionPage', orderedItems: [ActivityPub::TagManager.instance.uri_for(unlisted_post)])
      expect(response.parsed_body).to_not have_key(:next)
    end

    it 'lists only public albums in the collection of the profile' do
      listed = make_album
      make_album(visibility: :unlisted)
      make_album(visibility: :private)
      get ap_account_ghost_albums_path(owner.id)

      expect(response.parsed_body).to include(type: 'Collection', totalItems: 1, items: [ap_account_ghost_album_url(owner.id, listed.id)])
    end

    it 'announces the album list at the actor only when there is a public album' do
      get short_account_path(username: owner.username), headers: { 'ACCEPT' => 'application/json' }
      expect(response.parsed_body).to_not have_key(:ghostAlbums)

      make_album(visibility: :private)
      Rails.cache.clear # the actor document is cached for 3 minutes (upstream behaviour)
      get short_account_path(username: owner.username), headers: { 'ACCEPT' => 'application/json' }
      expect(response.parsed_body).to_not have_key(:ghostAlbums)

      make_album
      Rails.cache.clear
      get short_account_path(username: owner.username), headers: { 'ACCEPT' => 'application/json' }
      expect(response.parsed_body[:ghostAlbums]).to eq ap_account_ghost_albums_url(owner.id)
    end
  end
end
