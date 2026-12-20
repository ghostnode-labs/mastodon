# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: album for the web UI (stage R4). Own code. item_count and cover only count posts the viewer may see;
# the cover never comes from a sensitive, content-warned or 18+ marked post.
class REST::GhostAlbumSerializer < ActiveModel::Serializer
  attributes :id, :account_id, :title, :description, :visibility, :uri, :url, :item_count, :status_ids,
             :cover_url, :cover_description, :created_at, :updated_at

  def id
    object.id.to_s
  end

  def account_id
    object.account_id.to_s
  end

  def uri
    ::Ghostnode::AlbumUris.instance.album_uri(object)
  end

  def url
    ::Ghostnode::AlbumUris.instance.album_url(object)
  end

  def item_count
    statuses.size
  end

  def status_ids
    statuses.map { |status| status.id.to_s }
  end

  def cover_url
    cover&.file&.url(:small)
  end

  def cover_description
    cover&.description
  end

  private

  def statuses
    @statuses ||= object.statuses_for(instance_options[:viewer])
  end

  # The cover is shown without a click-through, so it never comes from a sensitive, content-warned or 18+ marked post.
  def cover
    @cover ||= statuses.lazy.filter_map { |status| cover_candidate?(status) && status.ordered_media_attachments.find(&:image?) }.first
  end

  def cover_candidate?(status)
    !status.sensitive? && status.spoiler_text.blank? && !::Ghostnode::Photos.adult_marked?(status)
  end
end
