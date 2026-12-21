# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode R6a: a fake GhostPictures (Pixelfed) for the import specs. Only invented data and invented pictures, never a real account.
# PixelfedFixture::Data holds the tables as plain Ruby rows; FixtureSource answers the Ghostnode::PixelfedImport::Source questions from them
# (same meaning as the SQL of MariadbSource); PixelfedFixture::Maria loads the same rows into a real MariaDB test schema (gn_r6a_pixelfed_test).
# Table layout: the part of Pixelfed v0.15.2 the import reads (database/migrations, read for orientation).
require 'open3'
require 'tmpdir'

module PixelfedFixture
  TABLES = %w(users profiles user_oidc_mappings statuses media collections collection_items followers dm_conversations dm_conversation_participants dm_messages dm_message_media).freeze

  DDL = <<~SQL
    CREATE TABLE users (id BIGINT PRIMARY KEY, deleted_at DATETIME NULL);
    CREATE TABLE profiles (id BIGINT PRIMARY KEY, user_id BIGINT NULL, domain VARCHAR(255) NULL, username VARCHAR(255) NULL, deleted_at DATETIME NULL, status VARCHAR(32) NULL, is_private TINYINT(1) NOT NULL DEFAULT 0, unlisted TINYINT(1) NOT NULL DEFAULT 0, cw TINYINT(1) NOT NULL DEFAULT 0);
    CREATE TABLE user_oidc_mappings (id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL, oidc_id VARCHAR(255) NOT NULL);
    CREATE TABLE statuses (id BIGINT PRIMARY KEY, profile_id BIGINT NULL, caption TEXT NULL, cw_summary TEXT NULL, is_nsfw TINYINT(1) NOT NULL DEFAULT 0, scope VARCHAR(32) NOT NULL DEFAULT 'public', type VARCHAR(32) NULL, in_reply_to_id BIGINT NULL, reblog_of_id BIGINT NULL, `local` TINYINT(1) NOT NULL DEFAULT 1, language VARCHAR(8) NULL, created_at DATETIME NULL, deleted_at DATETIME NULL);
    CREATE TABLE media (id BIGINT PRIMARY KEY, status_id BIGINT NULL, profile_id BIGINT NULL, media_path VARCHAR(512) NOT NULL, caption VARCHAR(1500) NULL, mime VARCHAR(64) NULL, `order` TINYINT NOT NULL DEFAULT 1, remote_media TINYINT(1) NOT NULL DEFAULT 0, deleted_at DATETIME NULL);
    CREATE TABLE collections (id BIGINT PRIMARY KEY, profile_id BIGINT NULL, title VARCHAR(255) NULL, description TEXT NULL, visibility VARCHAR(32) NOT NULL DEFAULT 'public', created_at DATETIME NULL);
    CREATE TABLE collection_items (id BIGINT PRIMARY KEY, collection_id BIGINT NOT NULL, `order` INT NULL, object_type VARCHAR(32) NOT NULL DEFAULT 'post', object_id BIGINT NOT NULL);
    CREATE TABLE followers (id BIGINT PRIMARY KEY, profile_id BIGINT NOT NULL, following_id BIGINT NOT NULL, created_at DATETIME NULL);
    CREATE TABLE dm_conversations (id BIGINT PRIMARY KEY, type VARCHAR(16) NOT NULL DEFAULT 'dm', created_at DATETIME NULL);
    CREATE TABLE dm_conversation_participants (id BIGINT PRIMARY KEY, conversation_id BIGINT NOT NULL, profile_id BIGINT NOT NULL);
    CREATE TABLE dm_messages (id BIGINT PRIMARY KEY, conversation_id BIGINT NOT NULL, profile_id BIGINT NOT NULL, type VARCHAR(32) NOT NULL DEFAULT 'text', body TEXT NULL, is_sensitive TINYINT(1) NOT NULL DEFAULT 0, created_at DATETIME NULL, deleted_at DATETIME NULL);
    CREATE TABLE dm_message_media (id BIGINT PRIMARY KEY, message_id BIGINT NOT NULL, media_id BIGINT NOT NULL, position TINYINT NOT NULL DEFAULT 0);
  SQL

  class Data
    attr_reader :rows, :media_root

    def initialize(media_root)
      @media_root = media_root
      @rows = TABLES.index_with { [] }
      @next = Hash.new(100)
    end

    def id(table) = (@next[table] += 1)

    # A person on GhostPictures with a GhostID (sub). Returns {user:, profile:}.
    def add_user(sub:, username:, private: false, deleted: false, status: nil, unlisted: false, cw: false)
      user = id(:users)
      profile = id(:profiles)
      @rows['users'] << { 'id' => user, 'deleted_at' => deleted ? '2026-01-01 00:00:00' : nil }
      @rows['profiles'] << { 'id' => profile, 'user_id' => user, 'domain' => nil, 'username' => username, 'deleted_at' => nil, 'status' => status, 'is_private' => private ? 1 : 0,
                            'unlisted' => unlisted ? 1 : 0, 'cw' => cw ? 1 : 0 }
      @rows['user_oidc_mappings'] << { 'id' => id(:user_oidc_mappings), 'user_id' => user, 'oidc_id' => sub.to_s } if sub
      { user: user, profile: profile }
    end

    def add_remote_profile(username:, domain:)
      profile = id(:profiles)
      @rows['profiles'] << { 'id' => profile, 'user_id' => nil, 'domain' => domain, 'username' => username, 'deleted_at' => nil, 'status' => nil, 'is_private' => 0, 'unlisted' => 0, 'cw' => 0 }
      profile
    end

    # media: [{path:, alt:, jpeg:/png:/raw:, mime:}] - the picture file is written under media_root
    def add_status(profile, caption: 'Ein Bild', scope: 'public', type: 'photo', nsfw: false, cw: nil, created_at: '2024-03-05 10:11:12', media: [], reply_to: nil, reblog: nil, language: 'de', deleted: false, local: 1)
      status = id(:statuses)
      @rows['statuses'] << { 'id' => status, 'profile_id' => profile, 'caption' => caption, 'cw_summary' => cw, 'is_nsfw' => nsfw ? 1 : 0, 'scope' => scope, 'type' => type,
                             'in_reply_to_id' => reply_to, 'reblog_of_id' => reblog, 'local' => local, 'language' => language, 'created_at' => created_at,
                             'deleted_at' => deleted ? '2026-01-01 00:00:00' : nil }
      media.each_with_index { |m, i| add_media(status, profile, order: i + 1, **m) }
      status
    end

    def add_media(status, profile, path:, alt: nil, order: 1, kind: :jpeg, remote: 0, write: true, mime: 'image/jpeg')
      write_picture(path, kind) if write
      media = id(:media)
      @rows['media'] << { 'id' => media, 'status_id' => status, 'profile_id' => profile, 'media_path' => path, 'caption' => alt, 'mime' => mime, 'order' => order, 'remote_media' => remote, 'deleted_at' => nil }
      media
    end

    def add_collection(profile, title: 'Urlaub', description: 'Sommer', visibility: 'public', items: [])
      collection = id(:collections)
      @rows['collections'] << { 'id' => collection, 'profile_id' => profile, 'title' => title, 'description' => description, 'visibility' => visibility, 'created_at' => '2024-04-01 08:00:00' }
      items.each_with_index { |status, i| @rows['collection_items'] << { 'id' => id(:collection_items), 'collection_id' => collection, 'order' => i, 'object_type' => 'post', 'object_id' => status } }
      collection
    end

    def add_follow(follower, target)
      @rows['followers'] << { 'id' => id(:followers), 'profile_id' => follower, 'following_id' => target, 'created_at' => '2024-02-02 02:02:02' }
    end

    def add_conversation(profiles, type: 'dm')
      conversation = id(:dm_conversations)
      @rows['dm_conversations'] << { 'id' => conversation, 'type' => type, 'created_at' => '2024-05-01 12:00:00' }
      profiles.each { |p| @rows['dm_conversation_participants'] << { 'id' => id(:dm_conversation_participants), 'conversation_id' => conversation, 'profile_id' => p } }
      conversation
    end

    def add_message(conversation, from, body, type: 'text', sensitive: false, created_at: '2024-05-01 12:00:01', deleted: false, media: [])
      message = id(:dm_messages)
      @rows['dm_messages'] << { 'id' => message, 'conversation_id' => conversation, 'profile_id' => from, 'type' => type, 'body' => body, 'is_sensitive' => sensitive ? 1 : 0,
                                'created_at' => created_at, 'deleted_at' => deleted ? '2026-01-01 00:00:00' : nil }
      media.each_with_index do |m, i|
        medium = add_media(nil, from, order: i + 1, **m)
        @rows['dm_message_media'] << { 'id' => id(:dm_message_media), 'message_id' => message, 'media_id' => medium, 'position' => i }
      end
      message
    end

    # JPEG with GPS position, camera data and a comment (libvips), PNG with text chunks, or raw bytes
    def write_picture(relative, kind)
      full = File.join(media_root, relative)
      FileUtils.mkdir_p(File.dirname(full))
      case kind
      when :jpeg
        Vips::Image.black(96, 64, bands: 3).copy(interpretation: :srgb).cast(:uchar).mutate do |m|
          m.set_type!(GObject::GSTR_TYPE, 'exif-ifd0-Make', 'GhostCam')
          m.set_type!(GObject::GSTR_TYPE, 'exif-ifd0-Model', 'Secret-Model-9000')
          m.set_type!(GObject::GSTR_TYPE, 'exif-ifd0-ImageDescription', 'Secret-Home-Address')
          m.set_type!(GObject::GSTR_TYPE, 'exif-ifd3-GPSLatitudeRef', 'N')
          m.set_type!(GObject::GSTR_TYPE, 'exif-ifd3-GPSLatitude', '52/1 31/1 0/1')
          m.set_type!(GObject::GSTR_TYPE, 'exif-ifd3-GPSLongitudeRef', 'E')
          m.set_type!(GObject::GSTR_TYPE, 'exif-ifd3-GPSLongitude', '13/1 24/1 0/1')
        end.write_to_file(full)
      when :png
        Vips::Image.black(40, 30, bands: 3).copy(interpretation: :srgb).cast(:uchar).write_to_file(full)
      else
        File.binwrite(full, kind.to_s)
      end
    end

    def rows_for(table) = @rows.fetch(table)
  end

  # Answers like MariadbSource, from the rows of Data.
  class FixtureSource
    include Ghostnode::PixelfedImport::Source

    def initialize(data)
      @data = data
    end

    def database_name = 'pixelfed'
    def check! = true

    def logins(after_id, limit)
      page(@data.rows_for('user_oidc_mappings').sort_by { |m| m['id'] }, after_id, limit) do |m|
        user = find('users', m['user_id'])
        profile = @data.rows_for('profiles').find { |p| p['user_id'] == m['user_id'] && p['domain'].nil? }
        next unless user && profile

        { 'map_id' => m['id'], 'oidc_id' => m['oidc_id'], 'user_id' => user['id'], 'profile_id' => profile['id'], 'username' => profile['username'],
          'user_deleted' => user['deleted_at'] ? 1 : 0, 'profile_deleted' => profile['deleted_at'] ? 1 : 0, 'profile_status' => profile['status'], 'is_private' => profile['is_private'],
          'unlisted' => profile['unlisted'], 'cw' => profile['cw'] }
      end
    end

    def statuses(profile_id, after_id, limit)
      rows = @data.rows_for('statuses').select { |s| s['profile_id'] == profile_id && s['local'] == 1 && s['deleted_at'].nil? }.sort_by { |s| s['id'] }
      page(rows, after_id, limit) { |s| s.slice('id', 'caption', 'cw_summary', 'is_nsfw', 'scope', 'type', 'in_reply_to_id', 'reblog_of_id', 'language', 'created_at', 'deleted_at') }
    end

    def media_of(status_ids)
      @data.rows_for('media').select { |m| status_ids.include?(m['status_id']) && m['deleted_at'].nil? }.sort_by { |m| [m['status_id'], m['order'], m['id']] }.map { |m| media_row(m) }
    end

    def collections(profile_id)
      @data.rows_for('collections').select { |c| c['profile_id'] == profile_id }.sort_by { |c| c['id'] }.map { |c| c.slice('id', 'title', 'description', 'visibility', 'created_at') }
    end

    def collection_items(collection_id)
      @data.rows_for('collection_items').select { |i| i['collection_id'] == collection_id }.sort_by { |i| [i['order'], i['id']] }.map { |i| i.slice('id', 'order', 'object_type', 'object_id') }
    end

    def local_follows(after_id, limit)
      local = ->(pid) { (p = find('profiles', pid)) && p['domain'].nil? && p['deleted_at'].nil? }
      rows = @data.rows_for('followers').select { |f| local.call(f['profile_id']) && local.call(f['following_id']) }.sort_by { |f| f['id'] }
      page(rows, after_id, limit) { |f| f.slice('id', 'profile_id', 'following_id', 'created_at') }
    end

    def dm_conversations(after_id, limit)
      rows = @data.rows_for('dm_conversations').select { |c| c['type'] == 'dm' }.sort_by { |c| c['id'] }
      page(rows, after_id, limit) do |c|
        { 'id' => c['id'], 'created_at' => c['created_at'], 'participants' => @data.rows_for('dm_conversation_participants').select { |p| p['conversation_id'] == c['id'] }.pluck('profile_id') }
      end
    end

    def dm_messages(conversation_id, after_id, limit)
      rows = @data.rows_for('dm_messages').select { |m| m['conversation_id'] == conversation_id && m['deleted_at'].nil? }.sort_by { |m| m['id'] }
      page(rows, after_id, limit) { |m| m.slice('id', 'conversation_id', 'profile_id', 'type', 'body', 'is_sensitive', 'created_at') }
    end

    def dm_media_of(message_ids)
      @data.rows_for('dm_message_media').select { |x| message_ids.include?(x['message_id']) }.sort_by { |x| [x['message_id'], x['position']] }.filter_map do |x|
        media = find('media', x['media_id'])
        { 'message_id' => x['message_id'], 'position' => x['position'], 'media' => media_row(media) } if media && media['deleted_at'].nil?
      end
    end

    def profile_domains(profile_ids)
      @data.rows_for('profiles').select { |p| profile_ids.include?(p['id']) }.map { |p| { 'id' => p['id'], 'domain' => p['domain'] } }
    end

    private

    def find(table, id) = @data.rows_for(table).find { |r| r['id'] == id }

    def media_row(m) = m.slice('id', 'status_id', 'media_path', 'caption', 'mime', 'order', 'remote_media')

    def page(rows, after_id, limit)
      rows.select { |r| r.fetch('id', r['map_id']) > after_id }.first(limit).filter_map { |r| yield r }
    end
  end

  # A real MariaDB test schema with the same rows, plus an account that may only read.
  module Maria
    DB = 'gn_r6a_pixelfed_test'
    USER = 'gn_r6a_ro'
    PASSWORD = 'TEST-ONLY-readonly-pw-0123456789'

    module_function

    def available?
      system('mariadb -uroot -e "SELECT 1" >/dev/null 2>&1')
    end

    def sql(statement, db: nil)
      out, err, status = Open3.capture3('mariadb', '-uroot', '--batch', '--raw', '--skip-column-names', '--default-character-set=utf8mb4', *Array(db), stdin_data: statement)
      raise "mariadb failed: #{err}" unless status.success?

      out
    end

    def quote(value)
      case value
      when nil then 'NULL'
      when Integer then value.to_s
      else "'#{value.to_s.delete("\0").gsub('\\', '\\\\\\\\').gsub("'", "''")}'"
      end
    end

    def load(data)
      drop
      sql("CREATE DATABASE `#{DB}` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;")
      sql(DDL, db: DB)
      inserts = TABLES.flat_map do |table|
        data.rows_for(table).map do |row|
          columns = row.keys.map { |k| "`#{k}`" }.join(', ')
          "INSERT INTO `#{table}` (#{columns}) VALUES (#{row.values.map { |v| quote(v) }.join(', ')});"
        end
      end
      sql(inserts.join("\n"), db: DB)
      sql("DROP USER IF EXISTS '#{USER}'@'localhost'; CREATE USER '#{USER}'@'localhost' IDENTIFIED BY '#{PASSWORD}'; GRANT SELECT ON `#{DB}`.* TO '#{USER}'@'localhost'; FLUSH PRIVILEGES;")
    end

    def drop
      sql("DROP DATABASE IF EXISTS `#{DB}`; DROP USER IF EXISTS '#{USER}'@'localhost';")
    end

    def env(extra = {})
      { 'GHOSTNODE_PIXELFED_DB_NAME' => DB, 'GHOSTNODE_PIXELFED_DB_USER' => USER, 'GHOSTNODE_PIXELFED_DB_PASSWORD' => PASSWORD, 'GHOSTNODE_PIXELFED_HOST' => 'pixel.example' }.merge(extra)
    end
  end
end
