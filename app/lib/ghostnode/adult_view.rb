# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5b): THE one reading check point for marked posts ("18+ content", column statuses.adult_mark).
#
# Every web and API request is "restricted": Status has a default scope (Ghostnode::AdultMark) that hides marked posts unless
# this module says the viewer passes the gate (Ghostnode::Gate.adult?, fresh answer, asked at most once per request and only when
# a Status query is built). Because it is a default scope, ALL reads are covered at once (timelines, profile, context, search,
# trends, notifications, direct lookups: RecordNotFound = 404, never 403, so nothing is revealed).
#   * fail closed: any doubt (no login, no GhostID, website unreachable, panic, 18+ off, exception) = hidden;
#   * a request that is not a normal logged-in web page or client-API call (ActivityPub, RSS, OEmbed, any other JSON, a rack app
#     outside ApplicationController) is "force closed": the gate is not even asked;
#   * panic / emergency stop: Gate.adult? checks the state first, state.changed clears the 5 s state cache, so the next request
#     hides everything; nothing marked is cached for viewers (the answer lives only in this request);
#   * code outside a request (Sidekiq, console, rake) is not restricted: workers need the real rows (delete, move, count). What
#     leaves the system from a worker is guarded where it leaves: Ghostnode::AdultFederation (federation), PushUpdateWorker /
#     FanOutOnWriteService (streaming), NotifyService (notifications, mail, web push).
module Ghostnode
  module AdultView
    # per request, reset by Rails after every request and job
    class State < ActiveSupport::CurrentAttributes
      attribute :restricted, :force_closed, :viewer, :opened
    end

    module_function

    # Rack middleware, first thing in a request: restricted AND force closed. ApplicationController (Ghostnode::Gate) relaxes this
    # for normal web pages and client-API calls; everything else stays closed.
    class Middleware
      def initialize(app)
        @app = app
      end

      def call(env)
        Ghostnode::AdultView.close!
        @app.call(env)
      ensure
        Ghostnode::AdultView::State.reset
      end
    end

    def close!
      State.restricted = true
      State.force_closed = true
      State.viewer = nil
      State.opened = nil
    end

    # viewer: callable returning the Account of the person asking (nil = nobody)
    def open_for!(viewer)
      State.restricted = true
      State.force_closed = false
      State.viewer = viewer
      State.opened = nil
    end

    # true = marked posts must not be shown / found / counted in this context
    def hidden?
      return false unless State.restricted
      return true if State.force_closed
      return !State.opened unless State.opened.nil?

      State.opened = resolve
      !State.opened
    rescue
      true
    end

    # the person asking when she passes the gate right now (Account), otherwise nil; used to address media files of marked posts
    def viewer_account
      return nil if hidden?

      State.viewer&.call
    rescue
      nil
    end

    # run a block with the full set of rows (the caller decides what may leave the system), e.g. the delivery check or moderation
    # of an account that passed the gate on its own
    def internal
      saved = [State.restricted, State.force_closed, State.viewer, State.opened]
      State.restricted = false
      yield
    ensure
      State.restricted, State.force_closed, State.viewer, State.opened = saved
    end

    # run a block as a closed request (nobody passes the gate), e.g. when a worker renders something that leaves the system for
    # somebody who is not checked (webhooks)
    def closed
      saved = [State.restricted, State.force_closed, State.viewer, State.opened]
      close!
      yield
    ensure
      State.restricted, State.force_closed, State.viewer, State.opened = saved
    end

    # run a block as a request of +account+ (opens only if that account passes the gate), e.g. a worker that renders for one person
    def as_viewer(account)
      saved = [State.restricted, State.force_closed, State.viewer, State.opened]
      open_for!(-> { account })
      yield
    ensure
      State.restricted, State.force_closed, State.viewer, State.opened = saved
    end

    # Reusable form of the same check point for code that builds its own Status relation (e.g. album endpoints): apply it to the
    # relation and the viewer (Account or nil). Marked posts (and rows whose mark is NULL) are left out unless the viewer passes the
    # gate right now; force-closed requests (ActivityPub, RSS, OEmbed) never open.
    def filter(relation, viewer)
      return relation.where(adult_mark: false) if State.restricted && State.force_closed

      Ghostnode::Gate.adult?(viewer) ? relation : relation.where(adult_mark: false)
    rescue
      relation.where(adult_mark: false)
    end

    def resolve
      account = State.viewer&.call
      account.present? && Ghostnode::Gate.adult?(account)
    rescue
      false
    end
    private_class_method :resolve
  end
end
