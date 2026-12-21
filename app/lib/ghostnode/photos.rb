# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: photo features (stage R4, docs/PLAN.md section 6). Own code. Idea source for the photo grids and albums:
# Pixelfed v0.15.2 (AGPL-3.0-only, https://github.com/pixelfed/pixelfed) - read for orientation only; the
# ported / adapted parts are listed in THIRD-PARTY.md (ghostsozials) and docs/third-party.json.
#
# * max_media_attachments: images per post, set by the server (env GHOSTNODE_MAX_MEDIA_ATTACHMENTS, 1..10, default 10).
#   Never more than 10: the web UI, other servers and the grids are built for that.
# * listable?(status): may this post appear in a public grid or a public album collection (no private, no sensitive,
#   no content warning, no 18+ mark). The 18+ mark (statuses.adult_mark, a later stage) is respected as soon as the column exists.
module Ghostnode
  module Photos
    HARD_MAX_MEDIA = 10
    # Lead decision (R6a): archive posts of an import (ghost_import_map, kind status) never appear in Discover - profile and albums show them.
    # Anti-join on the index (source, kind, target_id), no id list.
    NOT_IMPORTED_SQL = "NOT EXISTS (SELECT 1 FROM ghost_import_map gim WHERE gim.target_id = statuses.id AND gim.kind = 'status' AND gim.source = 'pixelfed')"
    DEFAULT_MAX_MEDIA = 10

    class << self
      def max_media_attachments(env = ENV)
        value = env['GHOSTNODE_MAX_MEDIA_ATTACHMENTS'].to_s.strip
        return DEFAULT_MAX_MEDIA unless value.match?(/\A\d{1,3}\z/)

        value.to_i.clamp(1, HARD_MAX_MEDIA)
      end

      # statuses.adult_mark does not exist before the 18+ stage; from then on it is respected without a code change here.
      def adult_column?
        Status.column_names.include?('adult_mark')
      end

      # Fail closed: once the column exists, only an explicit false counts as "not marked" (nil = unknown = marked).
      def adult_marked?(status)
        adult_column? && status.adult_mark != false
      end

      # Posts for public grids (Discover) as a scope. Never: sensitive, content warning, 18+ mark, private/unlisted/direct, imported archive posts.
      def discover_scope
        scope = Status.public_visibility
          .where(sensitive: false, spoiler_text: '')
          .where(reblog_of_id: nil)
          .where(id: media_status_ids)
        scope = scope.where(adult_mark: false) if adult_column? # fail closed: NULL (unknown) stays out
        scope.where(NOT_IMPORTED_SQL)
      end

      # Is this post allowed in the public ActivityPub collection of an album?
      def federable?(status)
        (status.public_visibility? || status.unlisted_visibility?) && status.reblog_of_id.nil? && !adult_marked?(status)
      end

      private

      def media_status_ids
        MediaAttachment.where(type: MediaAttachment.types[:image]).where.not(status_id: nil).select(:status_id)
      end
    end
  end
end
