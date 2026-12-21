# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (R6a): alsoKnownAs for the Move of the GhostPictures (Pixelfed) actors to the GhostSocials account of the same GhostID.
# Mastodon and other servers accept a Move only when the TARGET lists the old actor in alsoKnownAs. This module decides which Pixelfed
# addresses may be listed, strictly:
#   * https, port 443, exactly the configured GhostPictures host (GHOSTNODE_PIXELFED_HOST), path /users/<name>, nothing else
#     (no query, fragment, login part, trailing path, other host or spelling);
#   * and only for the account that the import mapped to exactly that Pixelfed profile (ghost_import_map, kind profile, label = name of the actor).
#     Nobody - not even a signed website call - can attach an arbitrary Pixelfed actor to an account.
# The Move itself is sent by Pixelfed (its own account migration), see docs/pixelfed-move.md.
module Ghostnode
  module PixelfedImport
    module Alias
      HOST_RE = /\A([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,63}\z/
      # Pixelfed names: letters, digits and at most one . _ - inside, not at the ends (max 30)
      NAME_RE = /\A[A-Za-z0-9](?:[A-Za-z0-9._-]{0,28}[A-Za-z0-9])?\z/

      module_function

      # Host of GhostPictures from the environment, or nil (nothing configured = no Pixelfed alias is ever accepted).
      # A host of the 18+ instance is never accepted (R6a review): its actors must never be linked to a GhostSocials account in public.
      def host(env = ENV)
        value = env['GHOSTNODE_PIXELFED_HOST'].to_s.strip.downcase
        value if HOST_RE.match?(value) && !FORBIDDEN_HOST.match?(value)
      end

      def actor_url(name, env = ENV)
        h = host(env)
        "https://#{h}/users/#{name}" if h && NAME_RE.match?(name.to_s)
      end

      # The Pixelfed name inside +value+ when it is exactly an actor address of GhostPictures, else nil.
      def actor_name(value, env = ENV)
        return nil unless value.is_a?(String) && value.length <= 200

        h = host(env)
        return nil if h.nil?

        uri = URI.parse(value)
        name = uri.path.to_s[%r{\A/users/([^/]+)\z}, 1]
        return nil unless uri.scheme == 'https' && uri.host == h && uri.port == 443 && uri.userinfo.nil? && uri.query.nil? && uri.fragment.nil?
        return nil unless name && NAME_RE.match?(name) && value == "https://#{h}/users/#{name}"

        name
      rescue URI::InvalidURIError
        nil
      end

      def actor?(value, env = ENV)
        !actor_name(value, env).nil?
      end

      # Did the import map this account to the Pixelfed profile with this actor name?
      def mapped?(account, value, env = ENV)
        name = actor_name(value, env)
        !name.nil? && Ghostnode::ImportMap.exists?(source: SOURCE, kind: 'profile', target_id: account.id, label: name)
      end

      # Actor addresses of all Pixelfed profiles mapped to this account (normally one).
      def actors_of(account, env = ENV)
        Ghostnode::ImportMap.where(source: SOURCE, kind: 'profile', target_id: account.id).filter_map { |entry| actor_url(entry.label, env) }
      end

      # op :set adds, :remove removes the mapped actor addresses of the account in alsoKnownAs; nothing else in the list is touched.
      # Returns the Array of addresses that were listed/removed.
      def apply!(account, operation, env = ENV)
        actors = actors_of(account, env)
        return [] if actors.empty?

        current = account.also_known_as
        updated = operation == :set ? (current + actors).uniq : current - actors
        raise Error, 'too many aliases' if updated.size > Account::ALSO_KNOWN_AS_HARD_LIMIT

        account.update!(also_known_as: updated) if updated != current
        actors
      end
    end
  end
end
