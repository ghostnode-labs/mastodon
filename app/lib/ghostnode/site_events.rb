# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: what the website tells GhostSocials on POST /siteapi (stage R1b): user.changed, state.changed, club.sync, ping.
# The request is already verified (signature, window, nonce) by Ghostnode::SiteApi.receive. Only fixed fields are accepted.
module Ghostnode
  module SiteEvents
    class BadRequest < StandardError; end

    # fields after which the sessions of the account end at once (ban, deactivation, deletion, 2FA loss, "sessions ended")
    REVOKE_FIELDS = %w(active ban deleted 2fa sessions).freeze
    # fields after which role and account state are looked at again (Ghostnode::AccountStateWorker, retried while the website is silent)
    STATE_FIELDS = %w(active ban deleted 2fa perms roles).freeze

    module_function

    def handle(act, params)
      case act
      when 'user.changed' then user_changed(params)
      when 'state.changed' then state_changed(params)
      when 'club.sync' then club_sync(params)
      when 'ping' then {}
      else raise BadRequest, 'unknown_act'
      end
    end

    def user_changed(params)
      sub = params['sub']
      field = params['field']
      raise BadRequest, 'bad_sub' unless sub.is_a?(String) && Ghostnode::Gate::SUB_RE.match?(sub)
      raise BadRequest, 'bad_field' unless Ghostnode::SiteApi::FIELDS_USER.include?(field)

      Ghostnode::Gate.invalidate_user(sub)
      if REVOKE_FIELDS.include?(field)
        identity = Identity.find_by(provider: Ghostnode::Gate::PROVIDER, uid: sub)
        revoke_sessions(identity.user) if identity&.user
      end
      Ghostnode::Gate.user_state(sub) # refresh the cached account data (best effort)
      Ghostnode::AccountStateWorker.perform_async(sub) if STATE_FIELDS.include?(field) && Identity.exists?(provider: Ghostnode::Gate::PROVIDER, uid: sub)
      {}
    end

    def state_changed(params)
      raise BadRequest, 'bad_field' unless Ghostnode::SiteApi::FIELDS_STATE.include?(params['field'])

      Ghostnode::Gate.invalidate_all # the next 18+ check asks the website again; unreachable = 18+ off
      Ghostnode::Gate.state
      {}
    end

    # Stage R7: the website says "club X changed" (op is only a hint). The state is fetched through the signed club.list /
    # club.events answers by Ghostnode::ClubSyncWorker; nothing of this message ends up in a post or account.
    def club_sync(params)
      club = params['club']
      raise BadRequest, 'bad_club' unless club.is_a?(Integer) && club.positive?
      raise BadRequest, 'bad_op' unless %w(upsert remove).include?(params['op'])

      Ghostnode::ClubSyncWorker.perform_async(club) if Ghostnode::Clubs.enabled?
      {}
    end

    # End all sessions, revoke all tokens and kill streaming connections of a local user.
    def revoke_sessions(user)
      user.session_activations.destroy_all
      user.revoke_access!
      RedisConnection.with { |r| r.publish("timeline:system:#{user.account_id}", { event: :kill }.to_json) } if user.account_id
      true
    rescue => e
      Rails.logger.error("ghostnode revoke_sessions: #{e.class}")
      false
    end
  end
end
