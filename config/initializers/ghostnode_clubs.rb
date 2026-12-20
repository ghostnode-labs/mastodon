# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R7): club service accounts (local, no user) count as confirmed/approved - see Ghostnode::ClubMark.
Rails.application.config.to_prepare do
  Account.prepend(Ghostnode::ClubMark) unless Account.include?(Ghostnode::ClubMark)
end
