# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: what the website tells GhostSocials on POST /siteapi (stage R1b): user.changed, state.changed, club.sync, ping, account.alias (R6b),
# peer.list (X4a, Ghostnode::PeerList - the only call that answers with posts), peer.report / peer.release / peer.drop (Ghostnode::PeerReport).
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
      when 'account.alias' then account_alias(params)
      when 'peer.list' then Ghostnode::PeerList.call(params)
      when 'peer.report' then Ghostnode::PeerReport.report(params)
      when 'peer.release' then Ghostnode::PeerReport.release(params)
      when 'peer.drop' then Ghostnode::PeerReport.drop(params)
      when 'peer.authority' then Ghostnode::PeerReport.authority(params)
      else raise BadRequest, 'unknown_act'
      end
    end

    def user_changed(params)
      sub = params['sub']
      field = params['field']
      raise BadRequest, 'bad_sub' unless sub.is_a?(String) && Ghostnode::Gate::SUB_RE.match?(sub)
      raise BadRequest, 'bad_field' unless Ghostnode::SiteApi::FIELDS_USER.include?(field)

      Ghostnode::Gate.invalidate_user(sub)
      Ghostnode::OwnCase.forget(sub) if field == 'deleted'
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

    # R6b: the website moves its own ActivityPub actors here with an ActivityPub Move. Before that the target account has to list the old actor in
    # alsoKnownAs. {sub, alias = https://<website host>/ap/u/<name> or (R6a) https://<GhostPictures host>/users/<name>, op = set|remove}. Only the account of this GhostID (identity of the sign-in) is
    # touched; no account (never signed in, disabled, suspended) -> linked false (the website then keeps the old actor and asks the person to sign in).
    # Answer: {linked, actor, acct}.
    def account_alias(params)
      sub = params['sub']
      op = params['op'].presence || 'set'
      raise BadRequest, 'bad_sub' unless sub.is_a?(String) && Ghostnode::Gate::SUB_RE.match?(sub)
      raise BadRequest, 'bad_op' unless %w(set remove).include?(op)

      pixelfed = Ghostnode::PixelfedImport::Alias.actor?(params['alias']) # R6a: actor of GhostPictures (Pixelfed), only for the account the import mapped to it
      raise BadRequest, 'bad_alias' unless pixelfed || website_actor_ok?(params['alias'])

      account = alias_account(sub)
      return { 'linked' => false } unless account
      raise BadRequest, 'alias_not_mapped' if pixelfed && op == 'set' && !Ghostnode::PixelfedImport::Alias.mapped?(account, params['alias'])

      current = account.also_known_as
      updated = op == 'set' ? (current + [params['alias']]).uniq : current - [params['alias']]
      raise BadRequest, 'too_many_aliases' if updated.size > Account::ALSO_KNOWN_AS_HARD_LIMIT

      account.update!(also_known_as: updated) if updated != current
      Ghostnode::Audit.write(action: 'siteapi.account_alias', target: "account:#{account.id}", sub: sub, meta: { 'op' => op, 'kind' => pixelfed ? 'pixelfed' : 'website' })
      { 'linked' => true, 'actor' => ActivityPub::TagManager.instance.uri_for(account), 'acct' => account.local_username_and_domain }
    end

    def website_actor_ok?(value)
      return false unless value.is_a?(String) && value.length <= 200

      uri = URI.parse(value)
      host = Ghostnode::SiteApi.website_actor_host
      host.present? && uri.scheme == 'https' && uri.host == host && uri.port == 443 && uri.userinfo.nil? && uri.query.nil? && uri.fragment.nil? &&
        Ghostnode::SiteApi::ALIAS_PATH_RE.match?(uri.path.to_s) && value == "https://#{host}#{uri.path}"
    rescue URI::InvalidURIError
      false
    end

    def alias_account(sub)
      user = Identity.find_by(provider: Ghostnode::Gate::PROVIDER, uid: sub)&.user
      account = user&.account
      return nil if account.nil? || user.disabled? || account.unavailable?

      account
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
