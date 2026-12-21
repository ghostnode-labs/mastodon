# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (R6a): reads GhostPictures (MariaDB) through the client program (`mariadb`, else `mysql`) - no extra gem in the bundle.
# * Only SELECT statements built here; numbers are cast with Integer(), no other value ever goes into a statement.
# * The password goes to the client in the environment (MYSQL_PWD), never in the argument list.
# * Each statement runs after "SET SESSION TRANSACTION READ ONLY" and with a time limit; check! refuses an account that has any
#   privilege except SELECT/USAGE (fail closed: an account that could write is not a read-only account).
# * Rows come back as one JSON object per line (JSON_OBJECT), so no escaping rules of the client can change a value.
require 'open3'
require 'json'

module Ghostnode
  module PixelfedImport
    class MariadbSource
      include Source

      READ_ONLY_PRIVILEGES = %w(SELECT USAGE).freeze
      STATEMENT_SECONDS = 120
      CLIENTS = %w(mariadb mysql).freeze

      def initialize(config)
        @config = config.validate!
      end

      def database_name
        scalar('SELECT DATABASE()')
      end

      def check!
        raise SourceError, 'connected to another database than configured' unless database_name == @config.db_name

        grants = lines('SHOW GRANTS FOR CURRENT_USER()')
        grants.each do |grant|
          privileges = grant[/\AGRANT (.+?) ON /i, 1]
          raise SourceError, 'cannot read the grants of the account' if privileges.nil?
          raise SourceError, 'the account has more than read rights (SELECT only is allowed)' unless privileges.split(',').map { |p| p.strip.upcase }.all? { |p| READ_ONLY_PRIVILEGES.include?(p) }
          raise SourceError, 'the account may pass on its rights (WITH GRANT OPTION)' if /WITH GRANT OPTION/i.match?(grant)
        end
        raise SourceError, 'the account has no grants' if grants.empty?

        missing = REQUIRED.flat_map do |table, columns|
          have = rows("SELECT JSON_OBJECT('c', COLUMN_NAME) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = #{quote_name(table)}").pluck('c')
          columns.reject { |column| have.include?(column) }.map { |column| "#{table}.#{column}" }
        end
        raise SourceError, "the schema is not the expected Pixelfed layout (missing: #{missing.first(5).join(', ')})" if missing.any?

        true
      end

      def logins(after_id, limit)
        rows(<<~SQL)
          SELECT JSON_OBJECT('map_id', m.id, 'oidc_id', m.oidc_id, 'user_id', u.id, 'profile_id', p.id, 'username', p.username,
                             'user_deleted', IF(u.deleted_at IS NULL, 0, 1), 'profile_deleted', IF(p.deleted_at IS NULL, 0, 1), 'profile_status', p.status, 'is_private', p.is_private,
                             'unlisted', p.unlisted, 'cw', p.cw)
          FROM user_oidc_mappings m
          JOIN users u ON u.id = m.user_id
          JOIN profiles p ON p.user_id = u.id AND p.domain IS NULL
          WHERE m.id > #{int(after_id)} ORDER BY m.id LIMIT #{int(limit)}
        SQL
      end

      def statuses(profile_id, after_id, limit)
        rows(<<~SQL)
          SELECT JSON_OBJECT('id', s.id, 'caption', s.caption, 'cw_summary', s.cw_summary, 'is_nsfw', s.is_nsfw, 'scope', s.scope, 'type', s.type,
                             'in_reply_to_id', s.in_reply_to_id, 'reblog_of_id', s.reblog_of_id, 'language', s.language,
                             'created_at', DATE_FORMAT(s.created_at, '%Y-%m-%d %H:%i:%s'), 'deleted_at', s.deleted_at)
          FROM statuses s
          WHERE s.profile_id = #{int(profile_id)} AND s.local = 1 AND s.deleted_at IS NULL AND s.id > #{int(after_id)}
          ORDER BY s.id LIMIT #{int(limit)}
        SQL
      end

      def media_of(status_ids)
        ids = Array(status_ids).map { |id| int(id) }
        return [] if ids.empty?

        rows("SELECT #{media_object} FROM media md WHERE md.status_id IN (#{ids.join(',')}) AND md.deleted_at IS NULL ORDER BY md.status_id, md.`order`, md.id")
      end

      def collections(profile_id)
        rows(<<~SQL)
          SELECT JSON_OBJECT('id', c.id, 'title', c.title, 'description', c.description, 'visibility', c.visibility,
                             'created_at', DATE_FORMAT(c.created_at, '%Y-%m-%d %H:%i:%s'))
          FROM collections c WHERE c.profile_id = #{int(profile_id)} ORDER BY c.id
        SQL
      end

      def collection_items(collection_id)
        rows(<<~SQL)
          SELECT JSON_OBJECT('id', i.id, 'order', i.`order`, 'object_type', i.object_type, 'object_id', i.object_id)
          FROM collection_items i WHERE i.collection_id = #{int(collection_id)} ORDER BY i.`order`, i.id
        SQL
      end

      def local_follows(after_id, limit)
        rows(<<~SQL)
          SELECT JSON_OBJECT('id', f.id, 'profile_id', f.profile_id, 'following_id', f.following_id, 'created_at', DATE_FORMAT(f.created_at, '%Y-%m-%d %H:%i:%s'))
          FROM followers f
          JOIN profiles a ON a.id = f.profile_id AND a.domain IS NULL AND a.deleted_at IS NULL
          JOIN profiles b ON b.id = f.following_id AND b.domain IS NULL AND b.deleted_at IS NULL
          WHERE f.id > #{int(after_id)} ORDER BY f.id LIMIT #{int(limit)}
        SQL
      end

      def dm_conversations(after_id, limit)
        conversations = rows(<<~SQL)
          SELECT JSON_OBJECT('id', c.id, 'created_at', DATE_FORMAT(c.created_at, '%Y-%m-%d %H:%i:%s'))
          FROM dm_conversations c WHERE c.type = 'dm' AND c.id > #{int(after_id)} ORDER BY c.id LIMIT #{int(limit)}
        SQL
        return [] if conversations.empty?

        participants = rows("SELECT JSON_OBJECT('conversation_id', p.conversation_id, 'profile_id', p.profile_id) FROM dm_conversation_participants p WHERE p.conversation_id IN (#{conversations.map { |c| int(c['id']) }.join(',')})")
        by_conversation = participants.group_by { |p| p['conversation_id'] }
        conversations.map { |c| c.merge('participants' => (by_conversation[c['id']] || []).pluck('profile_id')) }
      end

      def dm_messages(conversation_id, after_id, limit)
        rows(<<~SQL)
          SELECT JSON_OBJECT('id', m.id, 'conversation_id', m.conversation_id, 'profile_id', m.profile_id, 'type', m.type, 'body', m.body,
                             'is_sensitive', m.is_sensitive, 'created_at', DATE_FORMAT(m.created_at, '%Y-%m-%d %H:%i:%s'))
          FROM dm_messages m WHERE m.conversation_id = #{int(conversation_id)} AND m.deleted_at IS NULL AND m.id > #{int(after_id)}
          ORDER BY m.id LIMIT #{int(limit)}
        SQL
      end

      def dm_media_of(message_ids)
        ids = Array(message_ids).map { |id| int(id) }
        return [] if ids.empty?

        rows(<<~SQL).map { |row| { 'message_id' => row['message_id'], 'position' => row['position'], 'media' => row['media'] } }
          SELECT JSON_OBJECT('message_id', x.message_id, 'position', x.position, 'media', #{media_object})
          FROM dm_message_media x JOIN media md ON md.id = x.media_id AND md.deleted_at IS NULL
          WHERE x.message_id IN (#{ids.join(',')}) ORDER BY x.message_id, x.position
        SQL
      end

      def profile_domains(profile_ids)
        ids = Array(profile_ids).map { |id| int(id) }
        return [] if ids.empty?

        rows("SELECT JSON_OBJECT('id', p.id, 'domain', p.domain) FROM profiles p WHERE p.id IN (#{ids.join(',')})")
      end

      private

      def media_object
        "JSON_OBJECT('id', md.id, 'status_id', md.status_id, 'media_path', md.media_path, 'caption', md.caption, 'mime', md.mime, 'order', md.`order`, 'remote_media', md.remote_media)"
      end

      def int(value) = Integer(value)

      def quote_name(name)
        raise SourceError, 'bad name' unless /\A[a-z_]+\z/.match?(name)

        "'#{name}'"
      end

      def rows(sql)
        lines(sql).map do |line|
          JSON.parse(line)
        rescue JSON::ParserError
          raise SourceError, 'the database answered with something that is not a row'
        end
      end

      def scalar(sql) = lines(sql).first

      def lines(sql)
        output = run(sql)
        output.split("\n").reject(&:empty?)
      end

      def client
        CLIENTS.find { |name| ENV['PATH'].to_s.split(File::PATH_SEPARATOR).any? { |dir| File.executable?(File.join(dir, name)) } } || raise(SourceError, 'no database client program (mariadb or mysql) found')
      end

      def run(sql)
        stdout, stderr, status = Open3.capture3(client_env, @config.db_bin || client, *client_args, stdin_data: "SET SESSION TRANSACTION READ ONLY;\nSET SESSION max_statement_time=#{STATEMENT_SECONDS};\n#{sql};\n")
        raise SourceError, "database client failed: #{stderr.to_s.lines.first.to_s.strip[0, 160]}" unless status.success?

        stdout.force_encoding(Encoding::UTF_8)
      rescue Errno::ENOENT
        raise SourceError, 'database client program not found'
      end

      def client_env
        @config.db_password.present? ? { 'MYSQL_PWD' => @config.db_password } : {}
      end

      def client_args
        # --no-defaults first: no option file (~/.my.cnf, /etc/mysql) can change the account, add an init command or switch the database
        args = %w(--no-defaults --batch --raw --skip-column-names --default-character-set=utf8mb4 --connect-timeout=10)
        args << "--user=#{@config.db_user}"
        if @config.db_host
          args << "--host=#{@config.db_host}" << "--port=#{@config.db_port || 3306}" << '--protocol=tcp'
          args << '--ssl' if @config.db_ssl
        else
          args << "--socket=#{@config.db_socket || '/run/mysqld/mysqld.sock'}" << '--protocol=socket'
        end
        args << @config.db_name
      end
    end
  end
end
