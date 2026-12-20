# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode (stage R7): link between an event of a website club and the status that announces it.
# == Schema Information
#
# Table name: ghost_club_events
#
#  id          :bigint(8)        not null, primary key
#  club_id     :bigint(8)        not null
#  event_id    :bigint(8)        not null
#  status_id   :bigint(8)
#  ends_at     :datetime         not null
#  fingerprint :string           default(""), not null
#
class Ghostnode::ClubEvent < ApplicationRecord
  self.table_name = 'ghost_club_events'

  validates :club_id, :event_id, :ends_at, presence: true

  def status
    Status.unscoped.find_by(id: status_id)
  end
end
