# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode (stage R5e): see Ghostnode::AdultSweep. A few portions per run, then the queue is free again.
class Ghostnode::AdultSweepWorker
  include Sidekiq::Worker

  PORTIONS = 10

  sidekiq_options queue: 'scheduler', retry: 0, lock: :until_executed, lock_ttl: 30.minutes.to_i

  def perform
    PORTIONS.times do
      break if Ghostnode::AdultSweep.step < Ghostnode::AdultSweep::BATCH
    end
  end
end
