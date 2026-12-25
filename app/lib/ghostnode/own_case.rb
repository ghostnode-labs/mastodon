# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode: nobody decides about themselves. A report about the own account, a held post of one's own and an appeal of one's
# own do not exist for that person - neither to read nor to act on (same answer as for an unknown number). Exempt: the owner and
# RootAdmins (as the website says in user.get) and the emergency accounts of the owner. Without an answer of the website nobody
# is exempt. Without the gate nothing changes. Own code.
module Ghostnode
  module OwnCase
    module_function

    def exempt?(user)
      return false if user.nil?
      return true if Ghostnode::Gate.emergency_user?(user)

      sub = Ghostnode::Gate.sub_for(user)
      state = sub && Ghostnode::Gate.user_state(sub)
      !state.nil? && (state['root'] == true || state['level'] == 'owner')
    end

    # is this (account_id = the reported or affected account) the user's own matter, so that it is hidden from them?
    def about?(account_id, user)
      Ghostnode::Gate.enabled? && !user.nil? && account_id == user.account_id && !exempt?(user)
    end

    # a relation of reports (or appeals) without the user's own matters
    def reports(scope, user)
      return scope unless Ghostnode::Gate.enabled? && !user.nil? && !exempt?(user)

      scope.where.not(target_account_id: user.account_id)
    end

    def appeals(scope, user)
      return scope unless Ghostnode::Gate.enabled? && !user.nil? && !exempt?(user)

      scope.where.not(account_id: user.account_id)
    end

    # the people to tell about a report on this account: everybody who handles reports, without the person it is about
    def recipients(account_id)
      User.those_who_can(:manage_reports).includes(:account).to_a.reject { |user| about?(account_id, user) }
    end
  end
end
