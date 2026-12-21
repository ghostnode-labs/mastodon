# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: albums for the web UI (stage R4). Own code.
#   GET    /api/v1/accounts/:account_id/ghost_albums   albums of a profile (those the viewer may see)
#   GET    /api/v1/ghost_albums/:id                    one album
#   GET    /api/v1/ghost_albums/:id/statuses           its posts in the saved order (only those the viewer may see)
#   POST   /api/v1/ghost_albums                        create (title, description, visibility, status_ids)
#   PUT    /api/v1/ghost_albums/:id                    change; status_ids replaces the posts and their order
#   DELETE /api/v1/ghost_albums/:id
# Reading honours the visibility of the album and of every single post; writing only for the owner.
class Api::V1::GhostAlbumsController < Api::BaseController
  rescue_from ActiveRecord::RecordInvalid do |e|
    render json: { error: e.record.errors.full_messages.to_sentence }, status: 422
  end

  before_action -> { authorize_if_got_token! :read, :'read:statuses' }, only: [:index, :show, :statuses]
  before_action -> { doorkeeper_authorize! :write, :'write:statuses' }, only: [:create, :update, :destroy]
  before_action :require_user!, only: [:create, :update, :destroy]
  before_action :set_account, only: :index
  before_action :set_album, only: [:show, :statuses, :update, :destroy]
  before_action :require_owner!, only: [:update, :destroy]

  def index
    return render json: [] if @account.unavailable?

    albums = GhostAlbum.where(account_id: @account.id).ordered.select { |album| listed_for_viewer?(album) }
    render json: albums, each_serializer: REST::GhostAlbumSerializer, viewer: current_account
  end

  def show
    render json: @album, serializer: REST::GhostAlbumSerializer, viewer: current_account
  end

  def statuses
    items = preload_collection(@album.statuses_for(current_account), Status) # R9: one query per association instead of one per post
    ::Ghostnode::Photos.preload_media_accounts(items)
    render json: items, each_serializer: REST::StatusSerializer, relationships: StatusRelationshipsPresenter.new(items, current_account&.id)
  end

  def create
    album = GhostAlbum.new(album_params.merge(account: current_account))
    GhostAlbum.transaction do
      album.save!
      album.replace_statuses!(status_ids_param) if params.key?(:status_ids)
    end
    render json: album, serializer: REST::GhostAlbumSerializer, viewer: current_account
  end

  def update
    GhostAlbum.transaction do
      @album.update!(album_params)
      @album.replace_statuses!(status_ids_param) if params.key?(:status_ids)
    end
    render json: @album.reload, serializer: REST::GhostAlbumSerializer, viewer: current_account
  end

  def destroy
    @album.destroy!
    render_empty
  end

  private

  def set_account
    @account = Account.without_requested_deletion.find(params[:account_id])
  end

  def set_album
    @album = GhostAlbum.find(params[:id])
    # unavailable or invisible albums look like missing ones, so nobody can probe for private albums
    raise ActiveRecord::RecordNotFound unless @album.visible_to?(current_account)
  end

  def require_owner!
    render json: { error: 'Forbidden' }, status: 403 unless @album.account_id == current_account.id
  end

  # unlisted albums are not shown in the list of others (only reachable by address)
  def listed_for_viewer?(album)
    return false unless album.visible_to?(current_account)

    current_account&.id == album.account_id || !album.unlisted_visibility?
  end

  # only a plain list of ids counts; anything else (hash, string) is treated as an empty list
  def status_ids_param
    params.permit(status_ids: [])[:status_ids] || []
  end

  def album_params
    params.permit(:title, :description, :visibility)
  end
end
