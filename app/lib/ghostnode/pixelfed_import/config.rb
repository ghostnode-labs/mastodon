# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (R6a): configuration of the Pixelfed import. Only from the environment (/etc/ghostnode/ghostsozials.env), no secret in code or argv.
#   GHOSTNODE_PIXELFED_DB_NAME      database of GhostPictures (required, e.g. "pixelfed"; never the 18+ instance)
#   GHOSTNODE_PIXELFED_DB_USER      read-only account (required)
#   GHOSTNODE_PIXELFED_DB_PASSWORD  its password (optional with a socket account; handed to the client by environment, not by argument)
#   GHOSTNODE_PIXELFED_DB_SOCKET    unix socket (default /run/mysqld/mysqld.sock) - or GHOSTNODE_PIXELFED_DB_HOST + _PORT (TCP, default port 3306)
#   GHOSTNODE_PIXELFED_DB_SSL=1     TLS for TCP connections
#   GHOSTNODE_PIXELFED_MEDIA_ROOT   Pixelfed storage/app directory (media_path of a row is relative to it; required)
#   GHOSTNODE_PIXELFED_HOST         host name of GhostPictures (actors https://<host>/users/<name>; needed for the Move alias)
#   GHOSTNODE_PIXELFED_DB_BIN       client program (default mariadb, else mysql)
module Ghostnode
  module PixelfedImport
    Config = Struct.new(:db_name, :db_user, :db_password, :db_socket, :db_host, :db_port, :db_ssl, :media_root, :host, :db_bin, keyword_init: true) do
      def self.from_env(env = ENV)
        new(
          db_name: env['GHOSTNODE_PIXELFED_DB_NAME'].to_s.strip,
          db_user: env['GHOSTNODE_PIXELFED_DB_USER'].to_s.strip,
          db_password: env['GHOSTNODE_PIXELFED_DB_PASSWORD'].to_s,
          db_socket: env['GHOSTNODE_PIXELFED_DB_SOCKET'].to_s.strip.presence,
          db_host: env['GHOSTNODE_PIXELFED_DB_HOST'].to_s.strip.presence,
          db_port: env['GHOSTNODE_PIXELFED_DB_PORT'].to_s.strip.presence,
          db_ssl: env['GHOSTNODE_PIXELFED_DB_SSL'] == '1',
          media_root: env['GHOSTNODE_PIXELFED_MEDIA_ROOT'].to_s.strip,
          host: env['GHOSTNODE_PIXELFED_HOST'].to_s.strip.downcase,
          db_bin: env['GHOSTNODE_PIXELFED_DB_BIN'].to_s.strip.presence
        )
      end

      # Raises ConfigError (fail closed) for anything that could point at the wrong instance or let the import write.
      def validate!
        raise ConfigError, 'GHOSTNODE_PIXELFED_DB_NAME is missing' if db_name.empty?
        raise ConfigError, 'GHOSTNODE_PIXELFED_DB_USER is missing' if db_user.empty?
        raise ConfigError, 'database name is not a plain identifier' unless /\A[A-Za-z0-9_]{1,64}\z/.match?(db_name)
        raise ConfigError, 'database user is not a plain identifier' unless /\A[A-Za-z0-9_.-]{1,80}\z/.match?(db_user)
        raise ConfigError, 'this database belongs to the 18+ instance and is never imported' if FORBIDDEN_DB_NAME.match?(db_name)
        raise ConfigError, 'GHOSTNODE_PIXELFED_MEDIA_ROOT is missing or not a directory' if media_root.empty? || !File.directory?(media_root)
        # the configured name AND the real directory behind it (symlinks resolved): a link to the 18+ media is refused as well
        raise ConfigError, 'the media directory belongs to the 18+ instance and is never imported' if FORBIDDEN_PATH.match?(media_root) || FORBIDDEN_PATH.match?(real_media_root)
        raise ConfigError, 'the host of GhostPictures is not a plain host name' if host.present? && !Ghostnode::PixelfedImport::Alias::HOST_RE.match?(host)
        raise ConfigError, 'the host belongs to the 18+ instance and is never used' if host.present? && FORBIDDEN_HOST.match?(host)
        raise ConfigError, 'port is not a number' if db_port.present? && !/\A[0-9]{1,5}\z/.match?(db_port)
        raise ConfigError, 'database host is not a plain host name' if db_host.present? && !/\A[A-Za-z0-9.:_-]{1,253}\z/.match?(db_host)
        raise ConfigError, 'the database host belongs to the 18+ instance and is never used' if db_host.present? && FORBIDDEN_HOST.match?(db_host)
        raise ConfigError, 'the database socket belongs to the 18+ instance and is never used' if db_socket.present? && FORBIDDEN_PATH.match?(db_socket)
        raise ConfigError, 'the database client must be mariadb or mysql (name or absolute path)' if db_bin.present? && !db_bin_ok?

        self
      end

      def real_media_root
        File.realpath(media_root)
      rescue SystemCallError
        raise ConfigError, 'GHOSTNODE_PIXELFED_MEDIA_ROOT cannot be resolved'
      end

      private

      def db_bin_ok?
        return MariadbSource::CLIENTS.include?(db_bin) unless db_bin.start_with?('/')

        MariadbSource::CLIENTS.include?(File.basename(db_bin)) && File.file?(db_bin) && File.executable?(db_bin)
      end
    end
  end
end
