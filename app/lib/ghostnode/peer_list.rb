# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: signed call "peer.list" of the website API (website -> GhostSocials, stage X4a; see Ghostnode::SiteApi). The website
# asks for marked posts of the LOCAL accounts it names (by GhostID), for one person it names. Own implementation.
#
# Nothing here reaches the outside: the answer is only signed JSON for the website, no inbox, feed, search, notification or
# webhook. Rules (all checked here again, the website is not trusted to have done it):
#   * the viewing account has to pass the gate right now (Ghostnode::Gate.adult?, fresh, fail closed), otherwise nothing at all;
#   * only local accounts that are neither suspended, limited, memorial nor disabled, whose GhostID is in the list, and that are
#     not blocked in either direction (and not muted by the viewer);
#   * only posts that are marked AND local (marked posts of other servers never, their authors shared nothing), public,
#     no boost, no reply, no quote, not removed or held, not over the hard limit (Ghostnode::MinorHold);
#   * "check" holds everything the post says in full (warning, text, every picture and video description, poll options); if that
#     does not fit, the post is left out - the website never filters on a shortened copy;
#   * pictures only as signed, short-lived addresses bound to the viewer (Ghostnode::PrivateMedia); a picture that is not in the
#     private storage is left out, never a public address. Videos only as a note.
module Ghostnode
  module PeerList
    MAX_SUBS = 100
    MAX_LIMIT = 20
    MAX_PICTURES = 4
    SHOW_CHARS = 1_000
    CHECK_CHARS = 20_000 # everything a post says, for the website's own word filter; longer = the post is left out
    ALT_CHARS = 1_500
    MAX_BYTES = 60_000 # items only; the website refuses answers over 64 KB
    BEFORE_RE = /\A[1-9][0-9]{0,18}\z/
    PICTURE_STYLE = 'small'

    module_function

    def call(params)
      viewer_sub, subs, before, limit = arguments(params)
      viewer = account_of(viewer_sub)
      # no account, no gate, panic, website silent: the same empty answer
      return { 'linked' => false, 'items' => [], 'more' => false } unless viewer && Ghostnode::Gate.adult?(viewer)

      Ghostnode::AdultView.internal { collect(viewer, subs, before, limit) }
    end

    def arguments(params)
      viewer = params['viewer']
      subs = params['subs']
      before = params['before'].nil? ? '' : params['before']
      limit = params['limit']
      raise Ghostnode::SiteEvents::BadRequest, 'bad_viewer' unless sub?(viewer)
      raise Ghostnode::SiteEvents::BadRequest, 'bad_subs' unless subs.is_a?(Array) && subs.size.between?(1, MAX_SUBS) && subs.all? { |s| sub?(s) }
      raise Ghostnode::SiteEvents::BadRequest, 'bad_before' unless before == '' || (before.is_a?(String) && BEFORE_RE.match?(before))
      raise Ghostnode::SiteEvents::BadRequest, 'bad_limit' unless limit.is_a?(Integer) && limit.between?(1, MAX_LIMIT)

      [viewer, subs.uniq, before, limit]
    end

    def sub?(value)
      value.is_a?(String) && Ghostnode::Gate::SUB_RE.match?(value)
    end

    def account_of(sub)
      user = Identity.find_by(provider: Ghostnode::Gate::PROVIDER, uid: sub)&.user
      account = user&.account
      account if account && !user.disabled? && !account.unavailable?
    end

    # { account id => [account, GhostID] } of the named accounts whose posts may be shown to the viewer (blocks in one query each)
    def authors(viewer, subs)
      rows = Identity.where(provider: Ghostnode::Gate::PROVIDER, uid: subs).includes(user: :account).filter_map do |identity|
        user = identity.user
        account = user&.account
        next unless account && account.local? && !user.disabled? && !account.unavailable? && !account.silenced? && !account.memorial?

        [account.id, [account, identity.uid]]
      end.to_h
      rows.except(*hidden_ids(viewer, rows.keys))
    end

    def hidden_ids(viewer, ids)
      (Block.where(account_id: viewer.id, target_account_id: ids).pluck(:target_account_id) +
        Block.where(account_id: ids, target_account_id: viewer.id).pluck(:account_id) +
        Mute.where(account_id: viewer.id, target_account_id: ids).pluck(:target_account_id)) - [viewer.id]
    end

    def scope(account_ids, before)
      scope = Status.unscoped.where(account_id: account_ids, adult_mark: true, local: true, deleted_at: nil, reblog_of_id: nil,
                                    in_reply_to_id: nil, reply: false, visibility: Status.visibilities[:public])
      scope = scope.where.not(id: Quote.where(status_id: Status.unscoped.where(account_id: account_ids).select(:id)).select(:status_id))
      scope = scope.where(statuses: { id: ...before.to_i }) unless before.empty?
      scope.reorder(id: :desc).includes(:account, :tags, :preloadable_poll, :media_attachments)
    end

    def collect(viewer, subs, before, limit)
      people = authors(viewer, subs)
      return { 'linked' => true, 'items' => [], 'more' => false } if people.empty?

      rows = scope(people.keys, before).limit(limit + 1).to_a
      more = rows.size > limit
      items = []
      last = nil
      bytes = 0
      rows.first(limit).each do |status|
        item = serialize(status, viewer, *people.fetch(status.account_id))
        if item
          size = JSON.generate(item).bytesize
          if bytes + size > MAX_BYTES && !items.empty?
            more = true
            break
          end
          if size <= MAX_BYTES # a single post that does not fit is left out
            bytes += size
            items << item
          end
        end
        last = status.id
      end
      # "last": the last post looked at (shown or not) - the website continues below it
      { 'linked' => true, 'items' => items, 'more' => more, 'last' => last.to_s }
    end

    def serialize(status, viewer, account, sub)
      return nil if Ghostnode::MinorHold.hit?(status) # hard limit, the same as for new posts

      pictures, video = media_of(status, viewer)
      full = [status.spoiler_text.presence, status.text.presence].compact.join("\n\n")
      check = [full, *status.media_attachments.map(&:description), *Array(status.preloadable_poll&.options)].compact_blank.join("\n")
      return nil if (full.empty? && pictures.empty?) || check.length > CHECK_CHARS

      {
        'id' => status.id.to_s, 'sub' => sub, 'at' => status.created_at.to_i,
        'name' => account.display_name.to_s[0, 100], 'user' => account.username,
        'text' => full[0, SHOW_CHARS], 'check' => check, 'media' => pictures, 'video' => video,
        # the website tells "changed and changed back" apart by this; null = never edited
        'edited_at' => status.edited_at&.to_i
      }
    end

    def media_of(status, viewer)
      video = false
      pictures = []
      status.ordered_media_attachments.each do |media|
        unless media.image?
          video = true
          next
        end
        next unless pictures.size < MAX_PICTURES && media.ghostnode_private? && media.file.present?

        style = picture_style(media)
        next unless style

        meta = media.file.meta&.dig(style) || {}
        pictures << { 'w' => meta['width'].to_i, 'h' => meta['height'].to_i, 'alt' => media.description.to_s[0, ALT_CHARS],
                      'path' => Ghostnode::PrivateMedia.path(media, 'f', style, viewer) }
      end
      [pictures, video]
    end

    # the preview picture, else the original; nil = neither file is there
    def picture_style(media)
      [PICTURE_STYLE, 'original'].find { |style| File.file?(media.file.path(style.to_sym).to_s) }
    end
  end
end
