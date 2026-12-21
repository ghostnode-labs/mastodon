# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: GET /api/v1/ghost_photos - public photo grid for "Entdecken" (stage R4). Own code, see Ghostnode::PhotoFeed.
class Api::V1::GhostPhotosController < Api::V1::Timelines::BaseController
  before_action -> { authorize_if_got_token! :read, :'read:statuses' }
  before_action :require_access!

  PERMITTED_PARAMS = %i(limit).freeze
  DEFAULT_LIMIT = 24

  def index
    cache_if_unauthenticated!
    @statuses = preload_collection(feed.get(limit_param(DEFAULT_LIMIT), max_id: params[:max_id], since_id: params[:since_id], min_id: params[:min_id]), Status)
    ::Ghostnode::Photos.preload_media_accounts(@statuses)
    render json: @statuses, each_serializer: REST::StatusSerializer, relationships: StatusRelationshipsPresenter.new(@statuses, current_user&.account_id)
  end

  private

  def feed
    @feed ||= ::Ghostnode::PhotoFeed.new(current_account)
  end

  def require_access!
    return if feed.allowed?

    if current_user
      render json: { error: 'Forbidden' }, status: 403
    else
      render json: { error: 'This method requires an authenticated user' }, status: 401
    end
  end

  def next_path
    api_v1_ghost_photos_url next_path_params
  end

  def prev_path
    api_v1_ghost_photos_url prev_path_params
  end
end
