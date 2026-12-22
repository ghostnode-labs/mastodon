# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode (stage R5e): a post got the mark later: the stored replies below it get it too (as at creation), in portions. Each
# newly marked reply queues its own run, so deep threads need no recursion. Replies of other local people are left alone: otherwise
# anybody could hide or withdraw them by marking the post above afterwards. They show nothing of the marked post.
class Ghostnode::AdultRepliesWorker
  include Sidekiq::Worker

  PORTION = 50

  sidekiq_options queue: 'pull', retry: 5

  def perform(status_id, after_id = 0)
    Ghostnode::AdultView.internal do
      author_id = Status.unscoped.where(id: status_id, adult_mark: true).pick(:account_id)
      next if author_id.nil?

      open = Status.unscoped.where(in_reply_to_id: status_id, adult_mark: false)
      replies = open.where(account_id: author_id).or(open.where(local: false)).where(id: (after_id + 1)..)
        .reorder(id: :asc).limit(PORTION).to_a
      replies.each { |reply| Ghostnode::AdultMark.apply!(reply) }
      self.class.perform_async(status_id, replies.last.id) if replies.size == PORTION
    end
  end
end
