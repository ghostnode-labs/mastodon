# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: ActivityPub / web addresses of albums (stage R4). Own code.
module Ghostnode
  class AlbumUris
    include Singleton
    include RoutingHelper

    def collection_uri(account)
      account.numeric_ap_id? ? ap_account_ghost_albums_url(account.id) : account_ghost_albums_url(account)
    end

    def album_uri(album, page: nil)
      account = album.account
      args = page ? { page: page } : {}
      account.numeric_ap_id? ? ap_account_ghost_album_url(account.id, album.id, **args) : account_ghost_album_url(account, album.id, **args)
    end

    # Web page of the album. /@user/albums/:id would fall into upstream's remote_accounts route and answer HTTP 404
    # (the page renders, but crawlers and other servers see "not found"); /albums/:id is served by the web app with 200.
    def album_url(album)
      "#{root_url}albums/#{album.id}"
    end

    def status_uri(status)
      ActivityPub::TagManager.instance.uri_for(status)
    end
  end
end
