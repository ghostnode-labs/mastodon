# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (R6a): the import itself. See Ghostnode::PixelfedImport for the rules. Phases (each one repeatable, resumable, idempotent):
#   1 profiles    Pixelfed profile <-> GhostSocials account of the same GhostID (ghost_import_map kind profile). No account yet = "pending".
#   2 posts       archive posts: local statuses WITHOUT any service (no distribution, fan-out, delivery, notification, webhook, mention processing)
#   3 albums      collections -> GhostAlbum (items only for posts that exist here)
#   4 follows     follows between two mapped local accounts
#   5 messages    two-person direct conversations between two mapped local accounts -> direct statuses
# --dry-run reads and counts, writes NOTHING (no row, no file, no run record). The protocol holds numbers and codes only.
module Ghostnode
  module PixelfedImport
    class Importer
      BATCH = 200
      MAX_ERRORS = Ghostnode::ImportRun::MAX_ERRORS
      POST_TYPES = %w(text photo photo:album video video:album photo:video:album).freeze
      DM_TYPES = %w(text emoji link photo photos video videos media).freeze
      VISIBILITY = { 'public' => :public, 'unlisted' => :unlisted, 'private' => :private }.freeze
      ALBUM_VISIBILITY = { 'public' => :public, 'unlisted' => :unlisted }.freeze
      MAX_MEDIA_BYTES = MediaAttachment::VIDEO_LIMIT
      LOCK_KEY = 6_100_041 # advisory lock of the import (any fixed number nobody else uses)

      Result = Struct.new(:counts, :errors, :dry_run, keyword_init: true)

      attr_reader :counts, :errors

      # source: object with the methods of Ghostnode::PixelfedImport::Source; media_root: Pixelfed storage/app directory
      def initialize(source:, media_root:, dry_run: false, only_sub: nil, allow_missing_media: false, logger: Rails.logger, clock: -> { Time.now.utc })
        @source = source
        @media_root = media_root.to_s
        @dry = dry_run
        @only_sub = only_sub.to_s.presence
        @allow_missing_media = allow_missing_media
        @logger = logger
        @clock = clock
        @counts = Hash.new(0)
        @errors = []
        @profiles = {} # Pixelfed profile id => Account (mapped, usable)
        @private_profiles = Set.new # Pixelfed profiles with is_private (all their posts are followers-only)
        @new_status_src = Set.new
      end

      def run
        @source.check!
        with_lock do
          @run = @dry ? nil : Ghostnode::ImportRun.create!(started_at: @clock.call)
          log('start', dry_run: @dry)
          begin
            phase_profiles
            phase_posts
            phase_albums
            phase_follows
            phase_messages
          ensure
            finish
          end
        end
        Result.new(counts: @counts.sort.to_h, errors: @errors, dry_run: @dry)
      end

      private

      # One real run at a time (two runs would race on the same rows). A dry run writes nothing and needs no lock.
      def with_lock
        return yield if @dry

        connection = ApplicationRecord.connection
        raise Error, 'another import is already running' unless connection.select_value("SELECT pg_try_advisory_lock(#{LOCK_KEY})")

        begin
          yield
        ensure
          connection.execute("SELECT pg_advisory_unlock(#{LOCK_KEY})")
        end
      end

      # ---------------------------------------------------------------- 1 profiles

      def phase_profiles
        each_page(->(after) { @source.logins(after, BATCH) }, 'map_id') { |row| profile(row) }
      end

      def profile(row)
        sub = row['oidc_id'].to_s
        return if @only_sub && @only_sub != sub

        count(:profiles_seen)
        return count(:profiles_skipped_deleted) if truthy?(row['user_deleted']) || truthy?(row['profile_deleted']) || row['profile_status'].present?
        return count(:profiles_skipped_bad_sub) unless Ghostnode::Gate::SUB_RE.match?(sub)

        identity = Identity.find_by(provider: Ghostnode::Gate::PROVIDER, uid: sub)
        account = identity&.user&.account
        return count(:profiles_pending) if account.nil? # no GhostSocials account yet: signs in later, then the next run picks it up
        return count(:profiles_unavailable) if identity.user.disabled? || account.unavailable?

        pid = row['profile_id']
        name = row['username'].to_s
        existing = map_entry('profile', pid)
        other = Ghostnode::ImportMap.where(source: SOURCE, kind: 'profile', target_id: account.id).where.not(src_id: pid).exists?
        if (existing && existing.target_id != account.id) || other
          return conflict('profile', pid, existing ? 'profile_target_changed' : 'account_has_other_profile')
        end

        note_name_conflict(account, name, pid)
        write { Ghostnode::ImportMap.create!(source: SOURCE, kind: 'profile', src_id: pid, target_id: account.id, label: name, created_at: @clock.call) } unless existing
        @profiles[pid] = account
        @private_profiles << pid if truthy?(row['is_private'])
        count(:profiles_mapped)
      end

      # The Mastodon name wins: a Pixelfed name that equals the name of ANOTHER local account changes nothing here (matching is by GhostID only).
      def note_name_conflict(account, name, pid)
        other = Account.find_local(name)
        return if other.nil? || other.id == account.id

        count(:name_conflicts)
        log('name_conflict', profile: pid, account: account.id, other_account: other.id)
      end

      # ---------------------------------------------------------------- 2 posts

      def phase_posts
        @profiles.each do |pid, account|
          after = 0
          loop do
            rows = @source.statuses(pid, after, BATCH)
            break if rows.empty?

            after = rows.last['id']
            media = @source.media_of(rows.pluck('id')).group_by { |m| m['status_id'] }
            done = mapped_ids('status', rows.pluck('id'))
            rows.each { |row| post(account, pid, row, media[row['id']] || [], done) }
          end
        end
      end

      def post(account, pid, row, media, done)
        count(:statuses_seen)
        return count(:statuses_done) if done.include?(row['id'])

        reason = skip_reason(row)
        return count(reason) if reason

        media = media.reject { |m| truthy?(m['remote_media']) }
        text = row['caption'].to_s
        return count(:statuses_skipped_empty) if text.strip.empty? && media.empty?

        visibility = visibility_of(row['scope'])
        return count(:statuses_skipped_visibility) if visibility.nil?

        if @dry
          media_files(media) # counts missing files
          return count(:statuses_would_import)
        end

        import_post(account, pid, row, media, visibility, text)
      rescue => e
        failure('status', row['id'], e)
      end

      def skip_reason(row)
        return :statuses_skipped_boost if row['reblog_of_id'].present? || row['type'] == 'share'
        return :statuses_skipped_reply if row['in_reply_to_id'].present? || row['type'] == 'reply'
        return :statuses_skipped_direct if row['scope'] == 'direct' # direct messages come with phase 5
        return :statuses_skipped_deleted if row['deleted_at'].present?
        return :statuses_skipped_type unless POST_TYPES.include?(row['type'].to_s)

        nil
      end

      # Pixelfed 'private' profile: every post is for followers only, whatever its own scope says. Unknown value: private (fail closed).
      def visibility_of(scope)
        VISIBILITY[scope.to_s] || :private
      end

      def import_post(account, pid, row, media, visibility, text)
        files = media_files(media)
        return if files.nil? # missing file: counted, post stays for the next run

        attachments = []
        status = nil
        begin
          attachments = files.map { |file| build_media(account, file) }
          created = parse_time(row['created_at'])
          ApplicationRecord.transaction do
            status = Status.new(
              account: account, text: text, spoiler_text: row['cw_summary'].to_s, sensitive: truthy?(row['is_nsfw']) || row['cw_summary'].present?,
              visibility: effective_visibility(visibility, pid), language: language_of(row['language']), local: true, created_at: created, updated_at: @clock.call,
              media_attachments: attachments, ordered_media_attachment_ids: attachments.map(&:id)
            )
            silence_hooks(status)
            status.save!
            Ghostnode::ImportMap.create!(source: SOURCE, kind: 'status', src_id: row['id'], target_id: status.id, created_at: @clock.call)
            files.pluck(:row).zip(attachments).each { |m, a| Ghostnode::ImportMap.create!(source: SOURCE, kind: 'media', src_id: m['id'], target_id: a.id, created_at: @clock.call) }
          end
        rescue
          attachments.each { |a| destroy_quietly(a) }
          raise
        end
        @new_status_src << row['id']
        count(:statuses_imported)
        count(:media_imported, attachments.size)
        log('status', src: row['id'], status: status.id)
      end

      # A private Pixelfed profile never becomes visible to more people than before: public/unlisted posts of it become followers-only.
      def effective_visibility(visibility, pid)
        @private_profiles.include?(pid) ? :private : visibility
      end

      # ---------------------------------------------------------------- 3 albums

      def phase_albums
        @profiles.each do |pid, account|
          @source.collections(pid).each do |collection|
            count(:collections_seen)
            album(account, collection)
          rescue => e
            failure('collection', collection['id'], e)
          end
        end
      end

      def album(account, collection)
        entry = map_entry('collection', collection['id'])
        items = @source.collection_items(collection['id']).select { |i| i['object_type'].to_s == 'post' }
        return count(:albums_would_import) if @dry && entry.nil?

        album = entry && GhostAlbum.find_by(id: entry.target_id)
        if album.nil?
          return count(:albums_skipped_limit) if GhostAlbum.where(account_id: account.id).count >= GhostAlbum::MAX_PER_ACCOUNT

          album = GhostAlbum.create!(
            account: account, title: collection['title'].to_s.presence || 'Album', description: collection['description'].to_s,
            visibility: ALBUM_VISIBILITY[collection['visibility'].to_s] || :private, position: GhostAlbum.where(account_id: account.id).count,
            created_at: parse_time(collection['created_at']), updated_at: @clock.call
          )
          Ghostnode::ImportMap.create!(source: SOURCE, kind: 'collection', src_id: collection['id'], target_id: album.id, created_at: @clock.call)
          count(:albums_imported)
          wanted = items
        else
          count(:albums_done)
          wanted = items.select { |i| @new_status_src.include?(i['object_id']) } # existing album: only posts that arrived in this run, nothing removed or re-added
        end
        add_album_items(album, wanted)
      end

      def add_album_items(album, wanted)
        targets = Ghostnode::ImportMap.where(source: SOURCE, kind: 'status', src_id: wanted.pluck('object_id')).pluck(:src_id, :target_id).to_h
        have = album.items.pluck(:status_id)
        wanted.each do |item|
          status_id = targets[item['object_id']]
          next count(:album_items_skipped_missing) if status_id.nil?
          next if have.include?(status_id)
          next count(:album_items_skipped_limit) if have.size >= GhostAlbum::MAX_ITEMS

          GhostAlbumItem.create!(album: album, status_id: status_id, position: item['order'].to_i, created_at: @clock.call)
          have << status_id
          count(:album_items_imported)
        rescue ActiveRecord::RecordInvalid
          count(:album_items_skipped_invalid)
        end
      end

      # ---------------------------------------------------------------- 4 follows

      def phase_follows
        each_page(->(after) { @source.local_follows(after, BATCH) }, 'id') { |row| follow(row) }
      end

      def follow(row)
        follower = @profiles[row['profile_id']]
        target = @profiles[row['following_id']]
        count(:follows_seen)
        return count(:follows_skipped_unmapped) if follower.nil? || target.nil? || follower.id == target.id
        return count(:follows_done) if map_entry('follow', row['id'])
        return count(:follows_skipped_blocked) if follower.blocking?(target) || target.blocking?(follower)

        if follower.following?(target)
          write { Ghostnode::ImportMap.create!(source: SOURCE, kind: 'follow', src_id: row['id'], target_id: follower.active_relationships.find_by(target_account_id: target.id).id, created_at: @clock.call) }
          return count(:follows_existing)
        end
        return count(:follows_would_import) if @dry

        ApplicationRecord.transaction do
          follow = Follow.create!(account: follower, target_account: target, created_at: parse_time(row['created_at']), updated_at: @clock.call)
          Ghostnode::ImportMap.create!(source: SOURCE, kind: 'follow', src_id: row['id'], target_id: follow.id, created_at: @clock.call)
        end
        count(:follows_imported)
      rescue => e
        failure('follow', row['id'], e)
      end

      # ---------------------------------------------------------------- 5 direct messages

      def phase_messages
        each_page(->(after) { @source.dm_conversations(after, BATCH) }, 'id') { |conversation| dm_conversation(conversation) }
      end

      def dm_conversation(conversation)
        count(:dm_conversations_seen)
        ids = conversation['participants'].uniq
        return count(:dm_conversations_skipped_not_two) unless ids.size == 2

        missing = ids.reject { |id| @profiles.key?(id) }
        unless missing.empty?
          remote = @source.profile_domains(missing).any? { |p| p['domain'].present? }
          return count(remote ? :dm_conversations_skipped_remote : :dm_conversations_skipped_unmapped)
        end

        accounts = ids.index_with { |id| @profiles[id] }
        conversation_id = dm_conversation_id(conversation)
        after = 0
        touched = false
        loop do
          messages = @source.dm_messages(conversation['id'], after, BATCH)
          break if messages.empty?

          after = messages.last['id']
          media = @source.dm_media_of(messages.pluck('id')).group_by { |m| m['message_id'] }
          done = mapped_ids('message', messages.pluck('id'))
          messages.each { |message| touched |= dm_message(accounts, conversation_id, message, media[message['id']] || [], done) }
        end
        reset_unread(accounts.values, conversation_id) if touched && !@dry
      rescue => e
        failure('dm_conversation', conversation['id'], e)
      end

      def dm_conversation_id(conversation)
        return nil if @dry

        entry = map_entry('dm_conversation', conversation['id'])
        return entry.target_id if entry

        created = Conversation.create!
        Ghostnode::ImportMap.create!(source: SOURCE, kind: 'dm_conversation', src_id: conversation['id'], target_id: created.id, created_at: @clock.call)
        created.id
      end

      # true when a message was created
      def dm_message(accounts, conversation_id, message, media, done)
        count(:dm_messages_seen)
        return count(:dm_messages_done) && false if done.include?(message['id'])

        sender = accounts[message['profile_id']]
        return count(:dm_messages_skipped_sender) && false if sender.nil?
        return count(:dm_messages_skipped_type) && false unless DM_TYPES.include?(message['type'].to_s)

        recipient = (accounts.values - [sender]).first
        media = media.sort_by { |m| m['position'].to_i }.map { |m| m['media'] }.reject { |m| truthy?(m['remote_media']) }
        body = message['body'].to_s
        return count(:dm_messages_skipped_empty) && false if body.strip.empty? && media.empty?

        if @dry
          media_files(media)
          count(:dm_messages_would_import)
          return false
        end

        import_dm(sender, recipient, conversation_id, message, media, body)
      rescue => e
        failure('message', message['id'], e)
        false
      end

      def import_dm(sender, recipient, conversation_id, message, media, body)
        files = media_files(media)
        return false if files.nil?

        attachments = []
        status = nil
        begin
          attachments = files.map { |file| build_media(sender, file) }
          ApplicationRecord.transaction do
            status = Status.new(
              account: sender, text: body, sensitive: truthy?(message['is_sensitive']), visibility: :direct, local: true, conversation_id: conversation_id,
              created_at: parse_time(message['created_at']), updated_at: @clock.call,
              media_attachments: attachments, ordered_media_attachment_ids: attachments.map(&:id)
            )
            silence_hooks(status)
            status.save!
            Mention.create!(status: status, account: recipient, silent: false) # the mention is what makes the status visible to the other person; it notifies nobody
            Ghostnode::ImportMap.create!(source: SOURCE, kind: 'message', src_id: message['id'], target_id: status.id, created_at: @clock.call)
            files.pluck(:row).zip(attachments).each { |m, a| Ghostnode::ImportMap.create!(source: SOURCE, kind: 'media', src_id: m['id'], target_id: a.id, created_at: @clock.call) }
            [sender, recipient].each { |account| AccountConversation.add_status(account, status) }
          end
        rescue
          attachments.each { |a| destroy_quietly(a) }
          raise
        end
        count(:dm_messages_imported)
        count(:media_imported, attachments.size)
        log('message', src: message['id'], status: status.id)
        true
      end

      # Old messages are not "new": the conversation list must not show them as unread.
      def reset_unread(accounts, conversation_id)
        AccountConversation.where(account_id: accounts.map(&:id), conversation_id: conversation_id).update_all(unread: false)
      end

      # ---------------------------------------------------------------- media

      # Resolved local files of Pixelfed media rows; nil (post waits for the next run) when one is missing, unless allow_missing_media.
      def media_files(media)
        files = media.map { |m| { row: m, path: resolve_media(m['media_path']) } }
        missing = files.count { |f| f[:path].nil? }
        if missing.positive?
          count(:media_missing, missing)
          return nil unless @allow_missing_media

          files.reject! { |f| f[:path].nil? }
        end
        files
      end

      # media_path is relative to Pixelfed's storage/app. Anything that does not resolve to a regular file INSIDE the media root is refused
      # (no absolute path, no "..", no symlink out of the root, never a path of the 18+ instance).
      def resolve_media(media_path)
        relative = media_path.to_s
        return nil if relative.empty? || relative.include?("\0") || relative.start_with?('/')

        root = File.realpath(@media_root)
        full = File.realpath(File.join(root, relative))
        return nil unless full.start_with?("#{root}#{File::SEPARATOR}") && File.file?(full) && File.size(full).positive? && File.size(full) <= MAX_MEDIA_BYTES
        return nil if Ghostnode::PixelfedImport::FORBIDDEN_PATH.match?(full)

        full
      rescue SystemCallError
        nil
      end

      # Goes through the normal upload model (Paperclip: content check, metadata removal, thumbnails), never a raw copy.
      def build_media(account, file)
        alt = file[:row]['caption'].to_s.delete("\0").strip.first(MediaAttachment::MAX_DESCRIPTION_LENGTH)
        File.open(file[:path], 'rb') { |io| MediaAttachment.create!(account: account, file: io, description: alt.presence) }
      end

      def destroy_quietly(attachment)
        attachment.destroy if attachment&.persisted?
      rescue => e
        @logger.warn("[pixelfed_import] cleanup failed #{e.class}")
      end

      # ---------------------------------------------------------------- helpers

      # No webhook for 1000 old posts, no "posts today" statistics: the callbacks of the model are replaced for this one object.
      def silence_hooks(status)
        status.define_singleton_method(:trigger_create_webhooks) { nil }
        status.define_singleton_method(:update_statistics) { nil }
      end

      def each_page(fetch, key, &block)
        after = 0
        loop do
          rows = fetch.call(after)
          break if rows.empty?

          rows.each(&block)
          after = rows.last[key]
        end
      end

      def map_entry(kind, src_id)
        Ghostnode::ImportMap.find_by(source: SOURCE, kind: kind, src_id: src_id)
      end

      def mapped_ids(kind, src_ids)
        Ghostnode::ImportMap.where(source: SOURCE, kind: kind, src_id: src_ids).pluck(:src_id).to_set
      end

      def write
        yield unless @dry
      end

      def truthy?(value)
        [true, 1, '1', 'true'].include?(value)
      end

      def parse_time(value)
        Time.find_zone!('UTC').parse(value.to_s) || @clock.call
      rescue ArgumentError
        @clock.call
      end

      def language_of(value)
        code = value.to_s.strip.downcase
        LanguagesHelper::SUPPORTED_LOCALES.key?(code.to_sym) ? code : nil
      end

      def count(key, by = 1)
        @counts[key] += by
        true
      end

      def conflict(kind, id, code)
        count(:conflicts)
        add_error(kind, id, code)
        log('conflict', kind: kind, src: id, code: code)
      end

      def failure(kind, id, error)
        count(:failures)
        add_error(kind, id, error.class.name.demodulize.underscore)
        log('failure', kind: kind, src: id, error: error.class.name)
      end

      def add_error(kind, id, code)
        @errors << { 'kind' => kind, 'src_id' => id, 'code' => code } if @errors.size < MAX_ERRORS
      end

      def log(event, **ids)
        @logger.info("[pixelfed_import] #{event} #{ids.map { |k, v| "#{k}=#{v}" }.join(' ')}".strip)
      end

      def finish
        counts = @counts.sort.to_h.transform_keys(&:to_s)
        log('finish', **counts.symbolize_keys)
        @run&.update!(finished_at: @clock.call, counts: counts, error_codes: @errors)
      end
    end
  end
end
