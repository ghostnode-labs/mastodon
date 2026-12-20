# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

# GhostNode fork, stage R4 (review): the image limit (Status::MEDIA_ATTACHMENTS_LIMIT, at most 10) also holds for posts of other
# servers. A remote post or edit with 20 images is accepted with the first 10 images, nothing fails, nothing more is stored or fetched.
RSpec.describe 'GhostNode image limit', type: :request do
  let(:limit) { Status::MEDIA_ATTACHMENTS_LIMIT }
  let(:sender) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/actor', followers_url: 'https://example.com/followers') }

  def attachments(count, prefix = 'img')
    Array.new(count) { |i| { type: 'Document', mediaType: 'image/png', url: "https://example.com/#{prefix}#{i}.png", name: "Bild #{i}" } }
  end

  before do
    stub_request(:get, %r{\Ahttps://example\.com/.+\.png\z}).to_return(body: attachment_fixture('emojo.png'), headers: { 'Content-Type' => 'image/png' })
  end

  it 'is 10 by default and never more' do
    expect(limit).to be_between(1, 10)
  end

  it 'keeps the first images of a remote post with 20 images and stores no more' do
    note = {
      id: 'https://example.com/notes/20', type: 'Note', content: 'zwanzig', to: 'https://www.w3.org/ns/activitystreams#Public',
      attributedTo: sender.uri, published: '2026-12-20T10:00:00Z', attachment: attachments(20)
    }
    create = { '@context': 'https://www.w3.org/ns/activitystreams', id: 'https://example.com/notes/20#create', type: 'Create', actor: sender.uri, object: note }

    expect { ActivityPub::Activity::Create.new(create.deep_stringify_keys, sender).perform }.to change(sender.statuses, :count).by(1)

    status = sender.statuses.last
    expect(status.ordered_media_attachments.size).to eq limit
    expect(status.ordered_media_attachments.map(&:remote_url)).to eq(attachments(limit).pluck(:url))
    expect(MediaAttachment.where(account: sender).count).to eq limit
  end

  it 'keeps the limit when a remote post is edited to 20 images' do
    status = Fabricate(:status, account: sender, uri: 'https://example.com/notes/edit', text: 'vorher')
    payload = {
      '@context': 'https://www.w3.org/ns/activitystreams', id: 'https://example.com/notes/edit', type: 'Note', content: 'nachher',
      updated: '2026-12-20T11:00:00Z', attachment: attachments(20, 'edit')
    }
    json = JSON.parse(payload.to_json)

    ActivityPub::ProcessStatusUpdateService.new.call(status, json, json)

    status.reload
    expect(status.ordered_media_attachments.size).to eq limit
    expect(MediaAttachment.where(account: sender).count).to eq limit
    expect(status.edits.last.ordered_media_attachment_ids.size).to eq limit
  end

  it 'refuses a local edit with more images than the limit' do
    user = Fabricate(:user)
    token = Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: 'read write')
    status = PostStatusService.new.call(user.account, text: 'eins', media_ids: [Fabricate(:media_attachment, account: user.account).id])
    media_ids = Array.new(limit + 1) { Fabricate(:media_attachment, account: user.account).id.to_s }

    put "/api/v1/statuses/#{status.id}", headers: { 'Authorization' => "Bearer #{token.token}" }, params: { status: 'zu viele', media_ids: media_ids }

    expect(response).to have_http_status(422)
    expect(status.reload.ordered_media_attachments.size).to eq 1
  end
end
