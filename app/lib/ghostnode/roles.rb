# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: roles come from the website (stage R5a). Mastodon's UserRole permissions of every GhostID account are mapped from
# what the website says in user.get (perms social.moderate / federation.moderate, level admin / owner, twofa_ok) and never edited
# locally. Five managed roles exist, created on demand; their permissions are fixed by this file and reset on every sync:
#   moderation            social.moderate                      reports, account actions
#   federation            federation.moderate                  domain blocks / allows, relays, instances
#   moderation_federation both
#   admin                 level admin (also RootAdmin)         Administrator (settings, roles, webhooks, rules, announcements ...)
#   owner                 level owner                          Administrator
# No verified answer (website unreachable) = nothing changes here (the gate still denies every moderation request, fail closed);
# an explicit answer "not active / banned / deleted / no rights / no 2FA" removes the role.
module Ghostnode
  module Roles
    SYNC_KEY = :ghostnode_roles_sync
    SYNC_INTERVAL = 60
    MODERATION = %i(view_dashboard view_audit_log manage_users manage_reports manage_taxonomies manage_appeals).freeze
    FEDERATION = %i(view_dashboard view_audit_log manage_federation).freeze

    MANAGED = {
      'moderation' => { name: 'GhostNode Moderation', position: 10, flags: MODERATION, legacy: 'Moderator' },
      'federation' => { name: 'GhostNode Föderation', position: 20, flags: FEDERATION, legacy: nil },
      'moderation_federation' => { name: 'GhostNode Moderation und Föderation', position: 30, flags: (MODERATION + FEDERATION).uniq, legacy: nil },
      'admin' => { name: 'GhostNode Admin', position: 100, flags: %i(administrator), legacy: 'Admin' },
      'owner' => { name: 'GhostNode Besitzerin', position: 1000, flags: %i(administrator), legacy: 'Owner' },
    }.freeze

    NAMES = MANAGED.values.pluck(:name).freeze

    module_function

    def managed_name?(name)
      NAMES.include?(name.to_s)
    end

    def managed?(role)
      !role.nil? && managed_name?(role.name)
    end

    # true while Ghostnode::Roles itself writes (the guards in Ghostnode::RoleGuard let only this through)
    def syncing?
      Thread.current[SYNC_KEY] == true
    end

    def syncing
      previous = Thread.current[SYNC_KEY]
      Thread.current[SYNC_KEY] = true
      yield
    ensure
      Thread.current[SYNC_KEY] = previous
    end

    # GhostID accounts only: their role is decided by the website. The emergency accounts (GHOSTNODE_EMERGENCY_USER_IDS, root only)
    # keep their local role even when they are linked to GhostID - otherwise one wrong answer of the website would take away the
    # very role the emergency access needs while the website is down (owner rule: never locked out). The gate still asks the
    # website for them whenever it answers.
    def site_managed?(user)
      Ghostnode::Gate.enabled? && !user.nil? && !Ghostnode::Gate.emergency_user?(user) && !Ghostnode::Gate.sub_for(user).nil?
    end

    # Which managed role (key of MANAGED) the website's account data grants; nil = none.
    def key_for(state)
      return nil unless state.is_a?(Hash) && state['found'] != false
      return nil unless state['active'] == true && state['banned'] != true && state['deleted'] != true && state['twofa_ok'] == true

      level = state['level'].to_s
      return 'owner' if level == 'owner'
      return 'admin' if level == 'admin'

      perms = Array(state['perms'])
      moderate = perms.include?('social.moderate')
      federate = perms.include?('federation.moderate')
      return 'moderation_federation' if moderate && federate
      return 'moderation' if moderate

      'federation' if federate
    end

    def permissions_for(key)
      spec = MANAGED[key] or return UserRole::Flags::NONE
      spec[:flags].reduce(UserRole::Flags::NONE) { |mask, flag| mask | UserRole::FLAGS.fetch(flag) }
    end

    # The managed role for a key; created when missing and set back to the fixed permissions when somebody changed it.
    def role_for(key)
      spec = MANAGED[key] or return nil
      mask = permissions_for(key)
      syncing do
        role = UserRole.find_by(name: spec[:name]) || build_role(spec, mask)
        role.update!(permissions: mask, position: spec[:position], require_2fa: false) if role.permissions != mask || role.position != spec[:position] || role.require_2fa?
        role
      end
    rescue ActiveRecord::RecordNotUnique
      UserRole.find_by!(name: spec[:name])
    end

    def build_role(spec, mask)
      legacy = spec[:legacy] && UserRole.find_by(name: spec[:legacy])
      attrs = { name: spec[:name], permissions: mask, position: spec[:position], highlighted: legacy&.highlighted? || false }
      attrs[:color] = legacy.color if legacy && legacy.color.present?
      attrs[:ghostnode_badge_shortcode] = legacy.ghostnode_badge_shortcode if legacy&.ghostnode_badge_shortcode.present?
      UserRole.create!(attrs)
    end

    # Brings the local role of a GhostID account in line with the website. state = user.get data (nil: ask, cached 30 s);
    # fresh: true asks again. Returns :unchanged, :changed, :no_identity or :unreachable.
    def sync(user, state: nil, fresh: false)
      return :no_identity unless site_managed?(user)

      sub = Ghostnode::Gate.sub_for(user)

      state ||= Ghostnode::Gate.user_state(sub, cache: !fresh)
      return :unreachable if state.nil?

      key = key_for(state)
      role = key && role_for(key)
      apply(user, role, key)
    rescue => e
      Rails.logger.error("ghostnode roles sync: #{e.class}")
      :unreachable
    end

    # at most once per minute and account (moderators on every request path of the gate)
    def sync_lazily(user)
      return unless Ghostnode::Gate.enabled?

      first = RedisConnection.with { |r| r.set("ghostnode:rolesync:#{user.id}", '1', nx: true, ex: SYNC_INTERVAL) }
      sync(user) if first
    rescue
      nil
    end

    def apply(user, role, key)
      return :unchanged if user.role_id == role&.id

      from = user.role&.name
      User.where(id: user.id).update_all(role_id: role&.id, updated_at: Time.now.utc)
      refresh_in_memory(user, role)
      Ghostnode::Audit.write(action: 'roles.sync', target: "user:#{user.id}", sub: Ghostnode::Gate.sub_for(user),
                             meta: { 'from' => from.to_s, 'to' => key || 'none' }, level: 'security')
      :changed
    end

    def refresh_in_memory(user, role)
      user.association(:role).reset
      user[:role_id] = role&.id
      user.clear_attribute_changes([:role_id])
    end
  end
end
