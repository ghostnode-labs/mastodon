# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: the list of the public albums of a profile as ActivityPub Collection (stage R4). Own code.
class ActivityPub::GhostAlbumListSerializer < ActivityPub::Serializer
  attributes :id, :type, :total_items, :attributed_to

  attribute :items

  def id
    ::Ghostnode::AlbumUris.instance.collection_uri(object)
  end

  def type
    'Collection'
  end

  def attributed_to
    ActivityPub::TagManager.instance.uri_for(object)
  end

  def total_items
    instance_options[:albums].size
  end

  def items
    instance_options[:albums].map { |album| ::Ghostnode::AlbumUris.instance.album_uri(album) }
  end
end
