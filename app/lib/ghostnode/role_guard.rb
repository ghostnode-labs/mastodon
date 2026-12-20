# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5a): rights come from the GhostNode centre, never from local editing. Included/prepended from
# config/initializers/ghostnode_gate.rb (no upstream file changes):
#   * User: the role of a GhostID account can only be set by Ghostnode::Roles (model validation, so admin pages, the API and the
#     command line are all covered);
#   * UserRole: the five managed roles cannot be created, changed or deleted by hand;
#   * Admin::RolesController / Admin::Users::RolesController: friendly hint instead of the edit pages.
# Accounts without a GhostID identity, the emergency accounts of the owner and installations with the gate off are not affected.
module Ghostnode
  module RoleGuard
    module UserModel
      extend ActiveSupport::Concern

      included do
        validate :ghostnode_role_comes_from_site, if: :role_id_changed?
      end

      private

      def ghostnode_role_comes_from_site
        return if Ghostnode::Roles.syncing? || !Ghostnode::Roles.site_managed?(self)

        errors.add(:role_id, I18n.t('ghostnode.roles.managed_hint'))
      end
    end

    module RoleModel
      extend ActiveSupport::Concern

      included do
        validate :ghostnode_role_is_managed, unless: -> { Ghostnode::Roles.syncing? }
        before_destroy :ghostnode_keep_managed_role, prepend: true
      end

      private

      def ghostnode_role_is_managed
        return unless Ghostnode::Gate.enabled?

        managed = Ghostnode::Roles.managed_name?(name) || (!new_record? && Ghostnode::Roles.managed_name?(name_was))
        errors.add(:base, I18n.t('ghostnode.roles.managed_hint')) if managed && (new_record? || changed?) # also no renaming another role to a managed name
      end

      def ghostnode_keep_managed_role
        return if Ghostnode::Roles.syncing? || !Ghostnode::Gate.enabled? || !Ghostnode::Roles.managed?(self)

        errors.add(:base, I18n.t('ghostnode.roles.managed_hint'))
        throw :abort
      end
    end

    # Admin::RolesController: no edit / update / destroy of the managed roles
    module RolesController
      extend ActiveSupport::Concern

      included do
        before_action :ghostnode_block_managed_role!, only: [:edit, :update, :destroy]
      end

      private

      def ghostnode_block_managed_role!
        return unless Ghostnode::Gate.enabled? && Ghostnode::Roles.managed?(@role)

        redirect_to admin_roles_path, alert: I18n.t('ghostnode.roles.managed_hint')
      end
    end

    # Admin::Users::RolesController: no manual role for GhostID accounts
    module UserRolesController
      extend ActiveSupport::Concern

      included do
        before_action :ghostnode_block_site_role!, only: [:show, :update]
      end

      private

      def ghostnode_block_site_role!
        return unless Ghostnode::Roles.site_managed?(@user)

        redirect_to admin_account_path(@user.account_id), alert: I18n.t('ghostnode.roles.managed_hint')
      end
    end
  end
end
