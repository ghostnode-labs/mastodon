# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: albums of a local profile as ActivityPub collections (stage R4). Own code.
#   GET /ap/users/:id/albums      -> Collection with the addresses of the public albums
#   GET /ap/users/:id/albums/:id  -> OrderedCollection of the post addresses
# Only albums with visibility public (listed in the index) or unlisted (reachable by address) are served; a private album is
# a 404. Posts: only public/unlisted ones (GhostAlbum#federable_statuses), never a private post. A blocked remote account gets nothing.
class ActivityPub::GhostAlbumsController < ActivityPub::BaseController
  PER_PAGE = 50

  vary_by -> { 'Signature' if authorized_fetch_mode? }

  before_action :require_account_signature!, if: :authorized_fetch_mode?
  before_action :check_blocked

  def index
    expires_in 3.minutes, public: public_fetch_mode?
    albums = GhostAlbum.where(account_id: @account.id).public_visibility.ordered.select(&:federable?) # R5b: no album that holds only marked posts

    render json: @account, serializer: ActivityPub::GhostAlbumListSerializer, albums: albums, adapter: ActivityPub::Adapter, content_type: 'application/activity+json'
  end

  def show
    album = GhostAlbum.where(account_id: @account.id).find(params[:id])
    return not_found unless album.federable?

    expires_in 3.minutes, public: public_fetch_mode?
    page = page_param
    return if performed?

    render json: album, serializer: ActivityPub::GhostAlbumSerializer, statuses: album.federable_statuses, per_page: PER_PAGE, page: page,
           adapter: ActivityPub::Adapter, content_type: 'application/activity+json'
  end

  private

  def page_param
    return nil if params[:page].blank?

    params[:page].to_s.match?(/\A\d{1,6}\z/) ? [params[:page].to_i, 1].max : not_found
  end

  def check_blocked
    return unless authorized_fetch_mode? && signed_request_account

    not_found if @account.blocking?(signed_request_account) || (signed_request_account.domain.present? && @account.domain_blocking?(signed_request_account.domain))
  end
end
