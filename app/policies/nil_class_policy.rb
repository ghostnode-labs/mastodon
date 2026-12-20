# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5b): a record that the reading check point (Ghostnode::AdultView) hid shows up as nil in associations, e.g.
# `authorize @poll.status, :show?` or `authorize @media_attachment.status, :show?`. Without a policy for nil Pundit raises
# NotDefinedError (an error page), which would tell a probing person that something hidden exists. Everything is denied instead,
# so the answer is the same 404 as for a record that does not exist.
class NilClassPolicy < ApplicationPolicy
  def respond_to_missing?(name, include_private = false)
    name.to_s.end_with?('?') || super
  end

  def method_missing(name, *args)
    return false if name.to_s.end_with?('?')

    super
  end
end
