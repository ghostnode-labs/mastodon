# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: audit trail on the website (stage R1b). Moderation and admin actions of GhostSocials are written to the website's
# audit log through the signed API (act audit.write) by a Sidekiq job - queued and retried, never dropped on an outage.
# The website validates again: action a-z 0-9 . _ : - (<= 64), target <= 120 characters, meta <= 12 simple fields.
module Ghostnode
  module Audit
    ACTION_RE = /\A[a-z][a-z0-9_.:-]{1,63}\z/
    META_KEY_RE = /\A[a-z][a-z0-9_]{0,23}\z/

    module_function

    # sub: GhostID number of the acting user or nil. Returns true when queued.
    def write(action:, target: '', sub: nil, meta: {}, level: 'info')
      return false unless Ghostnode::SiteApi.configured?

      payload = build(action, target, sub, meta, level)
      return false unless payload

      Ghostnode::AuditWorker.perform_async(payload)
      true
    rescue => e
      Rails.logger.error("ghostnode audit: #{e.class}") # auditing must never break the action itself
      false
    end

    def build(action, target, sub, meta, level)
      action = action.to_s.downcase.gsub(/[^a-z0-9_.:-]/, '_')[0, 64]
      return nil unless ACTION_RE.match?(action)

      clean = {}
      meta.to_h.first(12).each do |key, value|
        key = key.to_s
        next unless META_KEY_RE.match?(key) && (value.nil? || value.is_a?(String) || value.is_a?(Numeric) || value == true || value == false)

        clean[key] = value.is_a?(String) ? value.gsub(/[[:cntrl:]]+/, ' ')[0, 100] : value
      end
      payload = { 'action' => action, 'target' => target.to_s.gsub(/[[:cntrl:]]+/, ' ')[0, 120], 'meta' => clean,
                  'level' => %w(info warn security).include?(level.to_s) ? level.to_s : 'info' }
      payload['sub'] = sub.to_s if sub && Ghostnode::Gate::SUB_RE.match?(sub.to_s)
      payload['meta'] = {} if clean.to_json.bytesize > 400
      payload
    end

    # Admin::ActionLog entry (moderation, roles, settings ...) -> audit.write
    def from_action_log(log)
      sub = Ghostnode::Gate.sub_for(log.account&.user)
      write(action: "mod.#{log.action}", target: "#{log.target_type.to_s.downcase}:#{log.target_id}", sub: sub,
            meta: { 'target_type' => log.target_type.to_s.downcase, 'target_id' => log.target_id.to_i }, level: 'security')
    end
  end
end
