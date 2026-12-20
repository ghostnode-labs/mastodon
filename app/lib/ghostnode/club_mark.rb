# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R7): a club service account is a local account WITHOUT a user (like the instance actor). Upstream treats every local
# account without a user as "not confirmed / not approved" and answers 404 for its profile, actor and API pages. This module (prepended to Account
# by config/initializers/ghostnode_clubs.rb, so that account.rb stays untouched) says "confirmed and approved, not disabled" for exactly the
# accounts that have a Ghostnode::ClubAccount row (and are local, Service, userless). Nobody can sign in as such an account (there is no user).
module Ghostnode
  module ClubMark
    def ghostnode_club?
      return @ghostnode_club if defined?(@ghostnode_club) && !@ghostnode_club.nil?

      @ghostnode_club = !id.nil? && domain.nil? && actor_type == 'Service' && user.nil? && Ghostnode::ClubAccount.exists?(account_id: id)
    end

    def user_confirmed?
      user.nil? && ghostnode_club? ? true : super
    end

    def user_approved?
      user.nil? && ghostnode_club? ? true : super
    end

    def user_pending?
      user.nil? && ghostnode_club? ? false : super
    end

    def user_unconfirmed?
      user.nil? && ghostnode_club? ? false : super
    end
  end
end
