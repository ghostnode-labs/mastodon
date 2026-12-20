# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: Discover grid (stage R4). Own code; idea (public photo grid without tracking or ranking) from Pixelfed v0.15.2.
# Public, local image posts, newest first. Never: private/unlisted/direct posts, sensitive or content-warned posts, 18+ marked posts,
# replies, boosts, suspended/silenced accounts, accounts forced to sensitive media by moderators, and accounts that did not choose
# to be discoverable (discoverable must be true; false and "never chosen" (nil) stay out - lead decision 2026-12-20, privacy first).
# Blocks and mutes of the signed-in viewer (both directions for blocks) are respected. Access follows the setting of the local
# live feed. No tracking, no ranking.
module Ghostnode
  class PhotoFeed
    def initialize(account)
      @account = account
    end

    def allowed?
      case Setting.local_live_feed_access
      when 'public' then true
      when 'authenticated' then @account&.user&.functional? || false
      when 'disabled' then @account&.user&.can?(:view_feeds) || false
      else false
      end
    end

    def get(limit, max_id: nil, since_id: nil, min_id: nil)
      return [] unless allowed?

      scope = Ghostnode::Photos.discover_scope
        .merge(Status.local)
        .not_reply
        .joins(:account).merge(Account.without_suspended.without_silenced.where(discoverable: true, sensitized_at: nil))
      scope = scope.merge(Status.not_excluded_by_account(@account)) if @account
      scope.to_a_paginated_by_id(limit, max_id: max_id, since_id: since_id, min_id: min_id)
    end
  end
end
