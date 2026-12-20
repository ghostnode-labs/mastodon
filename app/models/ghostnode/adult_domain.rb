# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5a): the separate server list. A server on it behaves like a suspended server in the general area
# (Ghostnode::DomainRule hooks DomainBlock). The list is kept out of every public and admin listing of domain blocks; only
# Admin pages behind the gate (Ghostnode::Admin::ServerStagesController) show it. Neutral names on purpose.
module Ghostnode
  class AdultDomain < ApplicationRecord
    include DomainNormalizable

    self.table_name = 'ghostnode_adult_domains'
    CACHE_KEY = 'ghostnode:adult_domains'
    CACHE_SECONDS = 60

    validates :domain, presence: true, uniqueness: true, domain: true

    after_commit :forget

    scope :by_domain, -> { order(:domain) }

    class << self
      # all listed domains (cached for a minute; changes clear the cache)
      def domains
        Rails.cache.fetch(CACHE_KEY, expires_in: CACHE_SECONDS) { pluck(:domain) }
      end

      # the listed domain a host falls under (the host itself or a parent domain), or nil; list: nil = cached list
      def match(host, list = nil)
        return nil if host.blank?

        name = Addressable::URI.new.tap { |u| u.host = host.to_s.strip.delete('/') }.normalized_host.to_s.downcase
        return nil if name.empty?

        list ||= domains
        parts = name.split('.')
        (0...parts.size).each do |i|
          candidate = parts.drop(i).join('.')
          return candidate if list.include?(candidate)
        end
        nil
      rescue Addressable::URI::InvalidURIError, IDN::Idna::IdnaError
        nil
      end

      def listed?(host)
        !match(host).nil?
      end
    end

    private

    def forget
      Rails.cache.delete(CACHE_KEY)
    end
  end
end
