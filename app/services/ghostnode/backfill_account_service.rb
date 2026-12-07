# frozen_string_literal: true

# GhostNode fork: loads a limited number of the most recent public posts of a
# remote account from its ActivityPub outbox (own implementation).
#
# Notes:
# - Only `Create` activities of the account itself with a public/unlisted audience
#   are used; boosts and non-public posts are ignored.
# - Posts inside Status::REAL_TIME_WINDOW are skipped: those would be fanned out
#   to feeds and could notify local users. The backfill only fills the history.
# - Everything goes through FetchRemoteStatusService (signed fetch, size and
#   host checks, Create activity processing without delivery).
class Ghostnode::BackfillAccountService < BaseService
  include JsonLdHelper
  include DomainControlHelper

  MAX_PAGES = 3

  # @param account [Account] remote account
  # @return [Integer] number of newly imported statuses
  def call(account, limit: Ghostnode::Backfill.limit)
    return 0 unless Ghostnode::Backfill.eligible?(account)

    @account = account
    @request_id = "ghostnode-backfill-#{account.id}-#{Time.now.utc.to_i}"

    items, = collection_items(account.outbox_url, max_pages: MAX_PAGES, max_items: limit, reference_uri: account.uri, on_behalf_of: local_follower)
    return 0 if items.blank?

    imported = items.filter_map { |item| candidate_from(item) }.first(limit).count { |candidate| import(candidate) }
    Rails.logger.info { "GhostNode backfill: imported #{imported} statuses for account #{account.id}" }
    imported
  end

  private

  def candidate_from(item)
    return unless item.is_a?(Hash) && equals_or_includes?(item['type'], 'Create')
    return unless value_or_id(first_of_value(item['actor'])) == @account.uri

    object = item['object']
    uri = value_or_id(object)
    return if uri.blank? || ActivityPub::TagManager.instance.local_uri?(uri) || non_matching_uri_hosts?(@account.uri, uri)
    return if object.is_a?(Hash) && !supported_object_type?(object)
    return unless public_audience?(item, object) && old_enough?(item, object)

    { uri: uri, object: object.is_a?(Hash) ? object : nil }
  end

  def supported_object_type?(object)
    equals_or_includes_any?(object['type'], ActivityPub::Activity::SUPPORTED_TYPES + ActivityPub::Activity::CONVERTED_TYPES)
  end

  def public_audience?(item, object)
    audience = as_array(item['to']) + as_array(item['cc'])
    audience += as_array(object['to']) + as_array(object['cc']) if object.is_a?(Hash)
    audience.any? { |entry| ActivityPub::TagManager.instance.public_collection?(value_or_id(entry)) }
  end

  def old_enough?(item, object)
    published = (object.is_a?(Hash) && object['published']) || item['published']
    published.present? && published.to_datetime < Status::REAL_TIME_WINDOW.ago
  rescue ArgumentError, TypeError
    false
  end

  def import(candidate)
    return false if Status.exists?(uri: candidate[:uri])

    status = ActivityPub::FetchRemoteStatusService.new.call(
      candidate[:uri],
      prefetched_body: embedded_body(candidate[:object]),
      on_behalf_of: local_follower,
      expected_actor_uri: @account.uri,
      request_id: @request_id
    )
    status.present? && status.account_id == @account.id
  rescue => e
    Rails.logger.debug { "GhostNode backfill: skipping #{candidate[:uri]}: #{e.class} #{e.message}" }
    false
  end

  # Inline objects are only trusted if attributed to the account itself.
  def embedded_body(object)
    return if object.nil?

    safe_prefetched_embed(@account, object, ActivityPub::TagManager::CONTEXT)
  end

  def local_follower
    return @local_follower if defined?(@local_follower)

    @local_follower = @account.followers.local.without_suspended.first
  end
end
