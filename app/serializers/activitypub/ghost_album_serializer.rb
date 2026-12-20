# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: an album as ActivityPub OrderedCollection (stage R4). Own code; the idea comes from Pixelfed's collections (v0.15.2).
# Holds only the addresses of public/unlisted posts (never a private post). Small albums carry the list directly,
# bigger ones point to pages (OrderedCollectionPage).
class ActivityPub::GhostAlbumSerializer < ActivityPub::Serializer
  attributes :id, :type, :name, :summary, :url, :attributed_to, :published, :updated, :total_items

  attribute :first, if: :paged_root?
  attribute :ordered_items, if: :inline_items?
  attribute :part_of, if: :page?
  attribute :next, if: :next_page?
  attribute :prev, if: :prev_page?

  def id
    ::Ghostnode::AlbumUris.instance.album_uri(object, page: page? ? page_number : nil)
  end

  def type
    if page?
      'OrderedCollectionPage'
    else
      'OrderedCollection'
    end
  end

  def name
    object.title
  end

  def summary
    return nil if object.description.blank?

    "<p>#{ERB::Util.html_escape(object.description).gsub("\n", '<br>')}</p>"
  end

  def url
    ::Ghostnode::AlbumUris.instance.album_url(object)
  end

  def attributed_to
    ActivityPub::TagManager.instance.uri_for(object.account)
  end

  def published
    object.created_at.iso8601
  end

  def updated
    object.updated_at.iso8601
  end

  def total_items
    instance_options[:statuses].size
  end

  def first
    ::Ghostnode::AlbumUris.instance.album_uri(object, page: 1)
  end

  def ordered_items
    page_items.map { |status| ::Ghostnode::AlbumUris.instance.status_uri(status) }
  end

  def part_of
    ::Ghostnode::AlbumUris.instance.album_uri(object)
  end

  def next
    ::Ghostnode::AlbumUris.instance.album_uri(object, page: page_number + 1)
  end

  def prev
    ::Ghostnode::AlbumUris.instance.album_uri(object, page: page_number - 1)
  end

  def page?
    page_number.present?
  end

  def paged_root?
    !page? && total_items > per_page
  end

  def inline_items?
    page? || total_items <= per_page
  end

  def next_page?
    page? && page_number * per_page < total_items
  end

  def prev_page?
    page? && page_number > 1
  end

  private

  def per_page
    instance_options[:per_page]
  end

  def page_number
    instance_options[:page]
  end

  def page_items
    all = instance_options[:statuses]
    return all unless page?

    all.slice((page_number - 1) * per_page, per_page) || []
  end
end
