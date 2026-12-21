# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: import of GhostPictures (Pixelfed v0.15.2) into GhostSocials (stage R6a, docs/PLAN.md section 11a).
# Own code. Pixelfed v0.15.2 (AGPL-3.0-only, https://github.com/pixelfed/pixelfed, commit b19607f1315b) was read for orientation only
# (database migrations for profiles, statuses, media, collections, followers, dm_* and user_oidc_mappings; storage path of the media;
# the ActivityPub Move pipeline) - no code taken; listed as "nurgelesen" in docs/third-party.json.
#
# What this is: a read-only, repeatable, resumable import that turns Pixelfed rows into ARCHIVE posts of the GhostSocials account of the same GhostID.
#   * accounts are matched ONLY by GhostID (user_oidc_mappings.oidc_id = Identity uid of the GhostID sign-in), never by name;
#   * posts become local statuses with their original date (and so their position in the id order), their visibility, sensitive flag and alt text,
#     created WITHOUT any service: no distribution, no fan-out, no ActivityPub delivery, no notification, no webhook, no FASP, no mention processing;
#     archived/draft/unknown posts are skipped, a private profile locks the account (never unlocks), archive posts stay out of Discover;
#   * images pass the normal upload pipeline (Paperclip, metadata removal), no raw copies;
#   * collections become albums (GhostAlbum), direct messages become direct statuses between the two local accounts, in-instance follows become follows;
#   * nothing 18+ ever: sensitive stays "sensitive", the 18+ mark is never set here; GhostStrip (darkroom) is never read.
# Nothing in Pixelfed is changed or deleted: the source is read through a read-only database account (refused when the account could write).
module Ghostnode
  module PixelfedImport
    SOURCE = 'pixelfed'
    # names that belong to the separate 18+ instance (GhostStrip / Darkroom) - never imported, whatever the configuration says
    FORBIDDEN_DB_NAME = /darkroom|strip|nsfw|18/i
    FORBIDDEN_PATH = /darkroom|strip|nsfw/i
    # host names of the 18+ instance (darkroom.<domain>) - never a source host, never an alias host (R6a review)
    FORBIDDEN_HOST = /darkroom|strip|nsfw|18/i

    class Error < StandardError; end
    class ConfigError < Error; end
    class SourceError < Error; end
  end
end
