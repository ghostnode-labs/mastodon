# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5a): applies a change of the separate server list to the accounts of that server, like a domain block of
# severity "suspend" (BlockDomainService with an in-memory rule, nothing is stored as a domain block; lifting undoes exactly that suspension).
module Ghostnode
  class AdultDomainWorker
    include Sidekiq::Worker

    sidekiq_options queue: 'pull', retry: 5

    # add:    perform(record_id, 'add')
    # remove: perform(domain, 'remove', created_at_iso)
    def perform(ref, action, stamp = nil)
      case action
      when 'add'
        record = Ghostnode::AdultDomain.find_by(id: ref)
        return if record.nil?

        BlockDomainService.new.call(rule(record.domain, record.created_at))
        Ghostnode::AdultSweep.restart # R5e: stored posts of that server get the mark
      when 'remove'
        return if Ghostnode::AdultDomain.exists?(domain: ref) # added again meanwhile

        # same effect as UnblockDomainService for a suspension, without a stored rule (its `destroy` would hit nothing) - but never
        # for a server that a real domain block still suspends or that is still listed under a parent domain
        at = Time.iso8601(stamp)
        listed = Ghostnode::AdultDomain.pluck(:domain) # uncached: the remove just happened
        Account.by_domain_and_subdomains(ref).where(suspended_at: at).distinct.pluck(:domain).each do |domain|
          next if DomainBlock.rule_for(domain)&.suspend? || !Ghostnode::AdultDomain.match(domain, listed).nil?

          Account.where(domain: domain, suspended_at: at).in_batches.update_all(suspended_at: nil, suspension_origin: nil)
        end
      end
    end

    private

    def rule(domain, created_at)
      DomainBlock.new(domain: domain, severity: :suspend, reject_media: true, created_at: created_at)
    end
  end
end
