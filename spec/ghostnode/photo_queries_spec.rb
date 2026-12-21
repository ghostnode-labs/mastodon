# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

# GhostNode fork, stage R9 (load test): the photo endpoints must not ask the database once per post (N+1).
RSpec.describe 'GhostNode photo endpoints: query count', type: :request do
  def photo(account)
    status = Fabricate(:status, account: account, visibility: :public)
    Fabricate(:media_attachment, account: account, status: status, type: :image)
    status
  end

  def queries(&block)
    sql = []
    callback = lambda do |_name, _start, _finish, _id, payload|
      sql << payload[:sql] unless %w(SCHEMA TRANSACTION CACHE).include?(payload[:name]) || payload[:cached]
    end
    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record', &block)
    sql.size
  end

  describe 'GET /api/v1/ghost_photos' do
    it 'needs the same number of queries for 2 posts of 2 authors and 6 posts of 6 authors' do
      2.times { photo(Fabricate(:account, discoverable: true)) }
      get '/api/v1/ghost_photos' # warm up (settings, caches)
      few = queries { get '/api/v1/ghost_photos' }

      4.times { photo(Fabricate(:account, discoverable: true)) }
      many = queries { get '/api/v1/ghost_photos' }

      expect(response.parsed_body.size).to eq 6
      expect(many).to eq few
    end
  end

  describe 'GET /api/v1/ghost_albums/:id/statuses' do
    it 'needs the same number of queries for 2 and for 6 posts' do
      owner = Fabricate(:account)
      album = GhostAlbum.create!(account: owner, title: 'Album', visibility: :public)
      add = lambda do |count|
        count.times do
          GhostAlbumItem.create!(album_id: album.id, status_id: photo(owner).id, position: album.items.count)
        end
      end

      add.call(2)
      get "/api/v1/ghost_albums/#{album.id}/statuses" # warm up
      few = queries { get "/api/v1/ghost_albums/#{album.id}/statuses" }

      add.call(4)
      many = queries { get "/api/v1/ghost_albums/#{album.id}/statuses" }

      expect(response.parsed_body.size).to eq 6
      expect(many).to eq few
    end
  end
end
