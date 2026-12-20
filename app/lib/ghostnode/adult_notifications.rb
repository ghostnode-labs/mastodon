# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5b): notifications about marked posts.
#   * reading: Notification.without_suspended (used by every notification listing and lookup) also merges `visible`, which leaves out
#     every notification about a marked post unless the viewer passes the gate (Ghostnode::AdultView, the one reading check point);
#   * creating: NotifyService drops a notification about a marked post unless the recipient passes the gate right now (so no push,
#     no mail, no streaming event about it reaches anybody else).
module Ghostnode
  module AdultNotifications
    # one EXISTS per kind of activity; Status = the post itself (boosts and quotes carry the mark of the original)
    HIDDEN_SQL = <<~SQL.squish
      NOT (
        (notifications.activity_type = 'Status' AND EXISTS (SELECT 1 FROM statuses s WHERE s.id = notifications.activity_id AND s.adult_mark))
        OR (notifications.activity_type = 'Mention' AND EXISTS (SELECT 1 FROM mentions m JOIN statuses s ON s.id = m.status_id WHERE m.id = notifications.activity_id AND s.adult_mark))
        OR (notifications.activity_type = 'Favourite' AND EXISTS (SELECT 1 FROM favourites f JOIN statuses s ON s.id = f.status_id WHERE f.id = notifications.activity_id AND s.adult_mark))
        OR (notifications.activity_type = 'Poll' AND EXISTS (SELECT 1 FROM polls p JOIN statuses s ON s.id = p.status_id WHERE p.id = notifications.activity_id AND s.adult_mark))
        OR (notifications.activity_type = 'Quote' AND EXISTS (SELECT 1 FROM quotes q JOIN statuses s ON (s.id = q.status_id OR s.id = q.quoted_status_id) WHERE q.id = notifications.activity_id AND s.adult_mark))
      )
    SQL

    module_function

    def visible
      Ghostnode::AdultView.hidden? ? Notification.where(HIDDEN_SQL) : Notification.all
    end

    # NotifyService: true = create no notification
    def drop?(notification, recipient)
      status = notification.target_status
      return false unless status&.adult_mark?

      !Ghostnode::Gate.adult?(recipient)
    rescue
      true
    end
  end
end
