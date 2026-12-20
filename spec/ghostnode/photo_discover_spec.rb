# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

# GhostNode fork, stage R4: Discover grid (GET /api/v1/ghost_photos).
RSpec.describe 'GhostNode Discover photo grid', type: :request do
  let(:author) { Fabricate(:account) }

  def photo(account: author, type: :image, **attrs)
    status = Fabricate(:status, { account: account, visibility: :public }.merge(attrs))
    Fabricate(:media_attachment, account: account, status: status, type: type)
    status
  end

  def discover(headers = nil, params = {})
    get '/api/v1/ghost_photos', headers: headers, params: params
    response.parsed_body.pluck(:id)
  end

  it 'lists public local image posts, newest first' do
    older = photo
    newer = photo
    expect(discover).to eq [newer.id.to_s, older.id.to_s]
  end

  it 'never lists sensitive, content-warned, private, unlisted, direct, reply, boosted or text-only posts' do
    ok = photo
    photo(sensitive: true)
    photo(spoiler_text: 'Warnung')
    photo(visibility: :unlisted)
    photo(visibility: :private)
    photo(visibility: :direct)
    photo(in_reply_to_id: ok.id, in_reply_to_account_id: ok.account_id, thread: ok)
    Fabricate(:status, account: author, visibility: :public)
    Fabricate(:status, account: author, visibility: :public, reblog: ok)
    expect(discover).to eq [ok.id.to_s]
  end

  it 'skips posts without an image' do
    ok = photo
    photo(type: :video)
    expect(discover).to eq [ok.id.to_s]
  end

  it 'asks for the 18+ mark in the query as soon as the column exists and never federates a marked post' do
    ok = photo
    expect(discover).to eq [ok.id.to_s]
    expect(Ghostnode::Photos.adult_marked?(ok)).to be false

    allow(Ghostnode::Photos).to receive(:adult_column?).and_return(true)
    sql = Ghostnode::Photos.discover_scope.to_sql
    expect(sql).to include('"statuses"."adult_mark" = FALSE')
    expect(sql).to_not include('adult_mark" IS NULL') # fail closed: an unknown mark is never treated as "not 18+"

    marked = photo
    marked.define_singleton_method(:adult_mark) { true }
    expect(Ghostnode::Photos.adult_marked?(marked)).to be true
    expect(Ghostnode::Photos.federable?(marked)).to be false

    unknown = photo
    unknown.define_singleton_method(:adult_mark) { nil }
    expect(Ghostnode::Photos.adult_marked?(unknown)).to be true
    expect(Ghostnode::Photos.federable?(unknown)).to be false

    clean = photo
    clean.define_singleton_method(:adult_mark) { false }
    expect(Ghostnode::Photos.federable?(clean)).to be true
  end

  it 'leaves out accounts that are not discoverable (false or never chosen) and accounts with forced sensitive media' do
    ok = photo
    photo(account: Fabricate(:account, discoverable: false))
    photo(account: Fabricate(:account, discoverable: nil))
    photo(account: Fabricate(:account, sensitized_at: Time.zone.now))
    expect(discover).to eq [ok.id.to_s]
  end

  it 'respects mutes of the viewer and blocks by the author' do
    ok = photo
    muted = Fabricate(:account)
    blocker = Fabricate(:account)
    hidden_muted = photo(account: muted)
    hidden_blocker = photo(account: blocker)
    user = Fabricate(:user)
    user.account.mute!(muted)
    blocker.block!(user.account)
    token = Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: 'read')
    ids = discover({ 'Authorization' => "Bearer #{token.token}" })
    expect(ids).to eq [ok.id.to_s]
    expect(ids).to_not include(hidden_muted.id.to_s, hidden_blocker.id.to_s)
  end

  it 'skips remote posts and posts of suspended or silenced accounts' do
    ok = photo
    photo(account: Fabricate(:account, domain: 'remote.example', uri: 'https://remote.example/users/x'), local: false, uri: 'https://remote.example/s/1')
    photo(account: Fabricate(:account, suspended_at: Time.zone.now))
    photo(account: Fabricate(:account, silenced_at: Time.zone.now))
    expect(discover).to eq [ok.id.to_s]
  end

  it 'respects the blocks of the signed-in viewer' do
    ok = photo
    blocked = Fabricate(:account)
    hidden = photo(account: blocked)
    user = Fabricate(:user)
    user.account.block!(blocked)
    token = Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: 'read')
    ids = discover({ 'Authorization' => "Bearer #{token.token}" })
    expect(ids).to eq [ok.id.to_s]
    expect(ids).to_not include(hidden.id.to_s)
  end

  it 'follows the access setting of the local feed' do
    photo
    Setting.local_live_feed_access = 'authenticated'
    get '/api/v1/ghost_photos'
    expect(response).to have_http_status(401)

    Setting.local_live_feed_access = 'disabled'
    token = Fabricate(:accessible_access_token, resource_owner_id: Fabricate(:user).id, scopes: 'read')
    get '/api/v1/ghost_photos', headers: { 'Authorization' => "Bearer #{token.token}" }
    expect(response).to have_http_status(403)
  ensure
    Setting.local_live_feed_access = 'public'
  end

  it 'pages with max_id and limit' do
    posts = Array.new(3) { photo }
    first = discover(nil, limit: 2)
    expect(first).to eq [posts[2].id.to_s, posts[1].id.to_s]
    expect(discover(nil, limit: 2, max_id: posts[1].id)).to eq [posts[0].id.to_s]
  end
end
