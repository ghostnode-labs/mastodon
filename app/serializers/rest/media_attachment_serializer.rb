# frozen_string_literal: true

class REST::MediaAttachmentSerializer < ActiveModel::Serializer
  include RoutingHelper

  # Please update `app/javascript/mastodon/api_types/media_attachments.ts` when making changes to the attributes

  attributes :id, :type, :url, :preview_url,
             :remote_url, :preview_remote_url, :text_url, :meta,
             :description, :blurhash

  def id
    object.id.to_s
  end

  def url
    if object.not_processed?
      nil
    elsif object.ghostnode_private? # GHOSTNODE (R5c): media of marked posts: short-lived signed address through the gate
      ghostnode_private_url('f', :original)
    elsif object.needs_redownload? || object.on_hold?
      media_proxy_url(object.id, :original)
    else
      full_asset_url(object.file.url(:original))
    end
  end

  def remote_url
    object.remote_url.presence
  end

  def preview_url
    if object.ghostnode_private? # GHOSTNODE (R5c)
      if object.thumbnail.present?
        ghostnode_private_url('t', :original)
      elsif object.file.styles.key?(:small)
        ghostnode_private_url('f', :small)
      end
    elsif object.needs_redownload? || object.on_hold?
      media_proxy_url(object.id, :small)
    elsif object.thumbnail.present?
      full_asset_url(object.thumbnail.url(:original))
    elsif object.file.styles.key?(:small)
      full_asset_url(object.file.url(:small))
    end
  end

  def preview_remote_url
    object.thumbnail_remote_url.presence
  end

  def text_url
    object.local? && object.shortcode.present? ? medium_url(object) : nil
  end

  def meta
    object.file.meta
  end

  private

  # GHOSTNODE (R5c): nil without a viewer behind the gate (fail closed)
  def ghostnode_private_url(kind, style)
    viewer = Ghostnode::AdultView.viewer_account
    return nil if viewer.nil?

    URI.join(root_url, Ghostnode::PrivateMedia.path(object, kind, style, viewer)).to_s
  end
end
