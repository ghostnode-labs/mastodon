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
      Ghostnode::Gate.enabled? && !user.nil? && account_ids(user).include?(account_id) && !exempt?(user)
    end

    # ... and the same for a report: about the own account, or filed by this person on the website
    def report?(report, user)
      return false unless Ghostnode::Gate.enabled? && !user.nil? && !exempt?(user)

      account_ids(user).include?(report.target_account_id) || report.status_ids.intersect?(reported_by(user))
    end

    # the GhostIDs of this person: the own one and the others the website says belong to the same person
    def subs(user)
      sub = Ghostnode::Gate.sub_for(user)
      return [] unless sub

      others = Ghostnode::Gate.user_state(sub)&.dig('ids')
      [sub] | Array(others).grep(Ghostnode::Gate::SUB_RE)
    end

    def account_ids(user)
      others = subs(user).drop(1)
      return [user.account_id] if others.empty?

      [user.account_id] | Identity.where(provider: Ghostnode::Gate::PROVIDER, uid: others).joins(:user).pluck('users.account_id')
    end

    # posts this person reported on the website (kept by Ghostnode::PeerReport)
    def reporter_key(sub)
      "ghostnode:peer:reporter:#{sub}"
    end

    def forget(sub)
      RedisConnection.with { |redis| redis.del(reporter_key(sub)) }
    end

    def reported_by(user)
      keys = subs(user).map { |sub| reporter_key(sub) }
      return [] if keys.empty?

      RedisConnection.with { |redis| keys.flat_map { |key| redis.smembers(key) } }.map(&:to_i)
    end

    # a relation of reports without the user's own matters
    def reports(scope, user)
      return scope unless Ghostnode::Gate.enabled? && !user.nil? && !exempt?(user)

      scope = scope.where.not(target_account_id: account_ids(user))
      filed = reported_by(user)
      filed.empty? ? scope : scope.where.not('reports.status_ids && ARRAY[?]::bigint[]', filed)
    end

    def appeals(scope, user)
      return scope unless Ghostnode::Gate.enabled? && !user.nil? && !exempt?(user)

      scope.where.not(account_id: account_ids(user))
    end

    # the people to tell about a report: everybody who handles reports, without those it is about or who filed it
    def recipients(account_id, status_ids = [])
      User.those_who_can(:manage_reports).includes(:account).to_a.reject do |user|
        about?(account_id, user) || (Ghostnode::Gate.enabled? && !exempt?(user) && status_ids.intersect?(reported_by(user)))
      end
    end
  end
end
