# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5a): servers of the separate list (Ghostnode::AdultDomain) count as suspended wherever Mastodon asks
# DomainBlock about a server (inbox, delivery, account processing, media). Prepended to DomainBlock's singleton class from
# config/initializers/ghostnode_gate.rb - the upstream model file stays untouched. `rule_for` is NOT changed: the admin pages that use
# it (domain block form, account page) must never show the separate list. Federation code that needs the rule object uses
# Ghostnode::DomainRule.rule_for (one hook in ActivityPub::ProcessAccountService).
module Ghostnode
  module DomainRule
    # an in-memory rule (never saved) with the effect of a suspension
    def self.rule_for(domain, existing = nil)
      return existing if existing&.suspend?
      return existing unless Ghostnode::AdultDomain.listed?(domain)

      DomainBlock.new(domain: Ghostnode::AdultDomain.match(domain), severity: :suspend, reject_media: true, reject_reports: false,
                      created_at: Time.now.utc)
    end

    def suspend?(domain)
      super || Ghostnode::AdultDomain.listed?(domain)
    end

    def blocked?(domain)
      super || Ghostnode::AdultDomain.listed?(domain)
    end

    def reject_media?(domain)
      super || Ghostnode::AdultDomain.listed?(domain)
    end
  end
end
