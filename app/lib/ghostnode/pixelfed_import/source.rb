# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (R6a): what the importer reads from GhostPictures. The importer talks only to this interface; production uses MariadbSource
# (read-only account, client program, no new gem), tests may use any object with the same methods. Every method returns an Array of Hashes
# with String keys and plain values (Integer, String, nil, true/false); dates are "YYYY-MM-DD HH:MM:SS" strings in UTC. Paging is by id (after_id).
# Table and column layout: Pixelfed v0.15.2 (database/migrations, read for orientation).
module Ghostnode
  module PixelfedImport
    module Source
      # Table and column names of the part of the schema the import reads. Missing ones stop the import before anything is written.
      REQUIRED = {
        'user_oidc_mappings' => %w(id user_id oidc_id),
        'users' => %w(id deleted_at),
        'profiles' => %w(id user_id domain username deleted_at status is_private unlisted cw),
        'statuses' => %w(id profile_id caption cw_summary is_nsfw scope type in_reply_to_id reblog_of_id local language created_at deleted_at),
        'media' => %w(id status_id profile_id media_path caption mime order remote_media deleted_at),
        'collections' => %w(id profile_id title description visibility created_at),
        'collection_items' => %w(id collection_id order object_type object_id),
        'followers' => %w(id profile_id following_id created_at),
        'dm_conversations' => %w(id type),
        'dm_conversation_participants' => %w(conversation_id profile_id),
        'dm_messages' => %w(id conversation_id profile_id type body is_sensitive created_at deleted_at),
        'dm_message_media' => %w(message_id media_id position),
      }.freeze

      # The name of the database the connection really uses (compared with the configured name before anything is read).
      def database_name = raise(NotImplementedError)

      # Raises SourceError unless the account cannot write (SELECT only) and all REQUIRED tables/columns exist.
      def check! = raise(NotImplementedError)

      # Logins of local profiles: [{map_id, oidc_id, user_id, profile_id, username, user_deleted, profile_deleted, profile_status, is_private,
      #   unlisted, cw}] - unlisted/cw are the moderation flags of Pixelfed admins (posts kept out of public timelines / always sensitive)
      def logins(after_id, limit) = raise(NotImplementedError)

      # Own statuses of one local profile, oldest id first: [{id, caption, cw_summary, is_nsfw, scope, type, in_reply_to_id, reblog_of_id, language, created_at, deleted_at}]
      def statuses(profile_id, after_id, limit) = raise(NotImplementedError)

      # Media rows of statuses: [{id, status_id, media_path, caption, mime, order, remote_media}] (not deleted)
      def media_of(status_ids) = raise(NotImplementedError)

      # Collections of one profile: [{id, title, description, visibility, created_at}]
      def collections(profile_id) = raise(NotImplementedError)

      # Items of one collection in order: [{id, order, object_type, object_id}]
      def collection_items(collection_id) = raise(NotImplementedError)

      # Follows between two LOCAL profiles, oldest id first: [{id, profile_id (follower), following_id, created_at}]
      def local_follows(after_id, limit) = raise(NotImplementedError)

      # Two-person conversations (type "dm"), oldest id first: [{id, created_at, participants: [profile_id, ...]}]
      def dm_conversations(after_id, limit) = raise(NotImplementedError)

      # Messages of one conversation, oldest id first, not deleted: [{id, conversation_id, profile_id, type, body, is_sensitive, created_at}]
      def dm_messages(conversation_id, after_id, limit) = raise(NotImplementedError)

      # Media of direct messages: [{message_id, position, media: {id, media_path, caption, mime, order, remote_media}}]
      def dm_media_of(message_ids) = raise(NotImplementedError)

      # Profile of an id, local or remote: {id, domain} or nil (decides whether a conversation partner is local)
      def profile_domains(profile_ids) = raise(NotImplementedError)
    end
  end
end
