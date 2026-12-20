# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode (stage R7): link between a club of the GhostNode website and the local service account that publishes it.
# == Schema Information
#
# Table name: ghost_club_accounts
#
#  id          :bigint(8)        not null, primary key
#  club_id     :bigint(8)        not null
#  account_id  :bigint(8)        not null
#  slug        :string           default(""), not null
#  state       :string           default("active"), not null
#  fingerprint :string           default(""), not null
#
class Ghostnode::ClubAccount < ApplicationRecord
  self.table_name = 'ghost_club_accounts'

  STATES = %w(active removed).freeze

  belongs_to :account
  validates :club_id, presence: true, uniqueness: true
  validates :state, inclusion: { in: STATES }

  def removed?
    state == 'removed'
  end
end
