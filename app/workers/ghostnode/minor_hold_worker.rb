# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode (stage R5e): see Ghostnode::MinorHold#finish
class Ghostnode::MinorHoldWorker
  include Sidekiq::Worker

  sidekiq_options queue: 'default', retry: 10

  def perform(status_id)
    Ghostnode::MinorHold.finish(status_id)
  end
end
