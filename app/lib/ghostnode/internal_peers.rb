# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5b): neutral mounting point `internal_peers` (docs/PLAN.md section 9) for connecting further GhostNode services
# locally. Empty on purpose: the default is NO peers, so nothing is connected and nothing is shared. Details are not part of this
# repository; they come later behind the gate. Never used for public federation. Fail closed: anything unexpected = no peers.
module Ghostnode
  module InternalPeers
    ENV_KEY = 'GHOSTNODE_INTERNAL_PEERS'

    NAME = /\A[a-z0-9][a-z0-9._-]{0,62}\z/
    MAX = 10

    module_function

    # the configured peers: opaque names (letters, digits, dot, dash), comma separated, at most 10. Default and every error: none.
    def list(env = ENV)
      return [] unless env['GHOSTNODE_GATE'] == 'true'

      env[ENV_KEY].to_s.split(/[\s,]+/).map(&:downcase).grep(NAME).uniq.first(MAX)
    rescue
      []
    end

    # nothing uses this yet; later stages ask here and get "no" unless a peer was configured by root
    def peer?(name, env = ENV)
      list(env).include?(name.to_s.downcase)
    rescue
      false
    end
  end
end
