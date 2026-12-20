# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5b): THE one outgoing check point for marked posts. Every delivery to a remote inbox (Create, Update, Announce,
# Like, Undo, Delete, Add/Remove, replies, relays ...) ends in ActivityPub::DeliveryWorker#perform, which asks this module first
# with the finished JSON. The JSON is scanned for the addresses of statuses; if one of them is marked (statuses.adult_mark), the
# delivery is dropped. Fail closed: JSON that cannot be read is dropped as well.
# Pulling is covered by the reading check point: ActivityPub controllers are always "force closed" (Ghostnode::AdultView), so
# fetching by id / URL, outbox, featured, replies and context collections never contain marked posts.
# One exception on purpose: the retraction of a post that is marked AFTER it was published (Ghostnode::AdultMark.retract) may
# send exactly a Delete of a Tombstone (or an Undo of an Announce) with the flag 'ghostnode_retract' - it carries no content.
module Ghostnode
  module AdultFederation
    MAX_URIS = 2_000
    MAX_DEPTH = 8

    module_function

    # json: the body that would be sent; options: the options of the delivery job
    def blocked?(json, options = {})
      data = parse(json)
      if data.nil? # not JSON: scan the raw text for addresses, so that nothing marked can hide in it
        uris = json.to_s.scan(%r{https?://[^\s"'<>\\]+})
        return false if uris.empty?

        return marked_uri?(uris.flat_map { |u| variants(u) }.uniq) || false
      end
      return true unless data.is_a?(Hash)

      uris = []
      return true unless collect(data, uris, 0) # too big or too deep to check completely: fail closed
      return false if uris.empty?

      marked = marked_uri?(uris.uniq)
      return false unless marked

      !(retraction?(data) && truthy?(options['ghostnode_retract'] || options[:ghostnode_retract]))
    rescue => e
      Rails.logger.warn("ghostnode adult federation: #{e.class}")
      true
    end

    # all strings that look like addresses, with the "/activity" suffix of the activity ids removed. false = the body could not be
    # read completely (more than MAX_URIS addresses or nested deeper than MAX_DEPTH) - the caller then drops the delivery.
    def collect(value, uris, depth)
      return false if uris.size > MAX_URIS

      case value
      when Hash, Array
        return false if depth >= MAX_DEPTH

        (value.is_a?(Hash) ? value.each_value : value.each).all? { |v| collect(v, uris, depth + 1) }
      when String
        uris.concat(variants(value)) if value.start_with?('http://', 'https://')
        uris.size <= MAX_URIS
      else
        true
      end
    end

    def variants(value)
      [value, value.sub(%r{/activity/?\z}, ''), value.sub(/#.*\z/, '')].uniq
    end

    def parse(json)
      json.is_a?(String) ? JSON.parse(json) : json
    rescue JSON::ParserError
      nil
    end

    def marked_uri?(uris)
      Ghostnode::AdultView.internal do
        uris.each_slice(500).any? { |slice| Status.unscoped.exists?(uri: slice, adult_mark: true) }
      end
    end

    def retraction?(data)
      object = data['object']
      case data['type']
      when 'Delete' then object.is_a?(Hash) && object['type'] == 'Tombstone'
      when 'Undo' then object.is_a?(Hash) && object['type'] == 'Announce'
      else false
      end
    end

    def truthy?(value)
      [true, 'true'].include?(value)
    end
  end
end
