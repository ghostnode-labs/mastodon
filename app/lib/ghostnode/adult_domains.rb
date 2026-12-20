# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5a): adding / removing a server of the separate list. Adding works by host alone (the person does not need
# to see the list) and suspends the accounts of that server in a background job; removing lifts exactly that suspension.
# Every change goes to the website's audit log. Wording in code and audit stays neutral ('server stage').
module Ghostnode
  module AdultDomains
    Result = Struct.new(:ok, :reason)

    module_function

    # host as typed; by: Account of the moderator (federation.moderate is checked by the controller)
    def add(host, by:)
      name = normalize(host)
      return Result.new(false, :invalid) if name.nil?
      return Result.new(true, :exists) if Ghostnode::AdultDomain.exists?(domain: name)

      record = Ghostnode::AdultDomain.create!(domain: name, created_by_account_id: by&.id)
      Ghostnode::AdultDomainWorker.perform_async(record.id, 'add')
      audit('server_stage.add', name, by)
      Result.new(true, :added)
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
      Result.new(false, :invalid)
    end

    def remove(record, by:)
      name = record.domain
      stamp = record.created_at
      record.destroy!
      Ghostnode::AdultDomainWorker.perform_async(name, 'remove', stamp.iso8601(6))
      audit('server_stage.remove', name, by)
      Result.new(true, :removed)
    end

    def normalize(host)
      value = host.to_s.strip.downcase.sub(%r{\Ahttps?://}, '').split('/').first.to_s
      return nil if value.empty? || value.length > 253

      name = Addressable::URI.new.tap { |u| u.host = value }.normalized_host
      return nil if name.blank?

      probe = Ghostnode::AdultDomain.new(domain: name)
      probe.valid?
      probe.errors.details[:domain].all? { |detail| detail[:error] == :taken } ? name : nil # only the format counts here, not "already listed"
    rescue Addressable::URI::InvalidURIError, IDN::Idna::IdnaError
      nil
    end

    def audit(action, domain, by)
      Ghostnode::Audit.write(action: action, target: "domain:#{domain}", sub: Ghostnode::Gate.sub_for(by&.user), level: 'security')
    end
  end
end
