# frozen_string_literal: true

class REST::RoleSerializer < ActiveModel::Serializer
  include RoutingHelper # GhostNode fork

  attributes :id, :name, :permissions, :color, :highlighted

  attribute :collection_limit

  # GhostNode fork: static image of the custom badge emoji (nil = default seal)
  attribute :badge_url

  def badge_url
    emoji = object.ghostnode_badge_emoji
    emoji && full_asset_url(emoji.image.url(:static))
  end

  def id
    object.id.to_s
  end

  def permissions
    object.computed_permissions.to_s
  end
end
