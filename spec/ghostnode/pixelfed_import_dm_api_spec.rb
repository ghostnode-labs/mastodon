# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'
require 'support/pixelfed_fixture'

# GhostNode fork, stage R6a (security review): imported direct messages seen through the API - only the two people, never a third one or a visitor.
RSpec.describe 'Ghostnode Pixelfed direct messages in the API', :attachment_processing, :ghostnode, type: :request do
  let(:root) { Dir.mktmpdir('pixelfed-media') }
  let(:data) { PixelfedFixture::Data.new(root) }
  let!(:alice_user) { ghostnode_user(sub: '42') }
  let!(:bob_user) { ghostnode_user(sub: '43') }
  let(:carol_user) { Fabricate(:user) }
  let(:messages) { Status.where(visibility: :direct).reorder(:id).to_a }

  after { FileUtils.rm_rf(root) }

  before do
    px_alice = data.add_user(sub: 42, username: 'alice_px')
    px_bob = data.add_user(sub: 43, username: 'bob_px')
    conversation = data.add_conversation([px_alice[:profile], px_bob[:profile]])
    data.add_message(conversation, px_alice[:profile], 'Hallo Bob', created_at: '2024-05-01 12:00:01')
    data.add_message(conversation, px_bob[:profile], 'Hallo Alice', created_at: '2024-05-01 12:05:00')
    Ghostnode::PixelfedImport::Importer.new(source: PixelfedFixture::FixtureSource.new(data), media_root: root).run
  end

  def headers_for(user) = { 'Authorization' => "Bearer #{Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: 'read').token}" }

  it 'lists the conversation for both people, unread false, and for nobody else' do
    [alice_user, bob_user].each do |user|
      get '/api/v1/conversations', headers: headers_for(user)
      expect(response).to have_http_status(200)
      body = response.parsed_body
      expect(body.size).to eq 1
      expect(body.first['unread']).to be false
      expect(body.first['last_status']['id']).to eq messages.last.id.to_s
    end
    get '/api/v1/conversations', headers: headers_for(carol_user)
    expect(response.parsed_body).to eq []
  end

  it 'answers 404 for a third person and a visitor, and the context shows the message only to the two people' do
    messages.each do |status|
      get "/api/v1/statuses/#{status.id}", headers: headers_for(carol_user)
      expect(response).to have_http_status(404)
      get "/api/v1/statuses/#{status.id}"
      expect(response).to have_http_status(404)
      get "/api/v1/statuses/#{status.id}/context", headers: headers_for(carol_user)
      expect(response).to have_http_status(404)
      get "/api/v1/statuses/#{status.id}", headers: headers_for(bob_user)
      expect(response).to have_http_status(200)
    end
    get "/api/v1/accounts/#{alice_user.account_id}/statuses", headers: headers_for(carol_user)
    expect(response.parsed_body.pluck('id')).to_not include(*messages.map { |s| s.id.to_s })
  end
end
