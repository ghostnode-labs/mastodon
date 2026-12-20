# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: clubs and events of the GhostNode website, published by GhostSocials (stage R7; decision A in ghostsozials docs/clubs-r7.md).
# Clubs and events stay in the website. For every public club that the club owner switched to "im Fediverse" there is ONE local service
# account (actor_type Service, user name club_<slug>, no login, no user) that posts the club's public events automatically. Mastodon gets
# no Group actors (decision A, not FEP-1b12). The website says "club X changed" (club.sync, only {club, op}); the state itself is always
# FETCHED through the signed answer of club.list / club.events - the sync message is only a hint, absence in the answer means "remove".
#
# Rules: never members, never members-only events, never 18+ (the website never lists them; here again every field is checked strictly);
# images only through the SSRF-safe fetcher (Account#avatar_remote_url= -> Request); event text has mentions, hashtags and foreign links
# neutralised and is posted with allowed_mentions: [] (a club text can never mention or notify a person); nothing is removed on a
# transport error; a moderator's own suspension of a club account is never undone by the sync; mass removal needs a second look.
module Ghostnode
  module Clubs
    extend Redisable
    extend Lockable

    SLUG_RE = /\A[a-z0-9][a-z0-9-]{2,31}\z/
    LANGS = %w(de en fr ja).freeze
    ZONE = 'Europe/Berlin'
    MAX_PAGES = 50
    MAX_NEW_POSTS = 10 # per club and run (no flood on the first sync)
    BRAKE_MIN = 2 # reconcile: removing more than half (and at least this many) of the accounts needs a human (an empty list by error never removes all)
    STATUS_MAX = 480
    NAME_MAX = Account::DISPLAY_NAME_LENGTH_LIMIT
    NOTE_MAX = Account::NOTE_LENGTH_LIMIT
    CONTROL_RE = /[[:cntrl:]]+/
    # every scheme Mastodon links (http(s), dat, ipfs, gemini, ...) plus www., xmpp: and magnet: (app/lib/extractor.rb)
    URL_RE = %r{(?:[a-z][a-z0-9+.-]*://|www\.|xmpp:|magnet:)\S*}i

    module_function

    def enabled?
      ENV['GHOSTNODE_CLUBS'].to_s.downcase != 'false' && Ghostnode::SiteApi.configured?
    end

    # --- entry points ----------------------------------------------------------------------------------------------

    # One club: fetch it from the website, then create/update (or remove) its account and its event posts.
    def sync(club_id)
      return false unless enabled? && club_id.positive?

      with_redis_lock("ghostnode:club:#{club_id}", autorelease: 5.minutes) do
        entry = fetch_club(club_id)
        entry ? publish(entry) : remove(club_id)
      end
      true
    end

    # All clubs: upsert everything the website lists; remove published clubs that are no longer listed - but only after a COMPLETE listing,
    # and not when this would remove more than half of the published clubs (BRAKE_MIN or more): that looks like an error, not a decision.
    def reconcile_all
      return false unless enabled?

      listed, present = fetch_all
      listed.each { |entry| sync_entry(entry) }
      # an entry with an unexpected field is "present, not published" - never "gone" (no removal because of a validation rule)
      gone = Ghostnode::ClubAccount.where(state: 'active').where.not(club_id: present).pluck(:club_id)
      active = Ghostnode::ClubAccount.where(state: 'active').count
      if gone.size >= BRAKE_MIN && gone.size * 2 > active
        audit('club.reconcile_brake', 'clubs', { 'gone' => gone.size, 'active' => active }, level: 'warn')
        return false
      end
      gone.each do |id|
        sync(id) # asks the website once more per club before removing
      rescue Mastodon::RaceConditionError
        nil # another run is on it
      end
      true
    end

    def sync_entry(entry)
      with_redis_lock("ghostnode:club:#{entry[:club]}", autorelease: 5.minutes) { publish(entry) }
    rescue Mastodon::RaceConditionError
      nil # another run is on it
    end

    # --- website answers ---------------------------------------------------------------------------------------------

    def fetch_club(club_id)
      answer = Ghostnode::SiteApi.call('club.list', { 'club' => club_id })
      clubs = answer['clubs']
      raise Ghostnode::SiteApi::Untrusted, 'club.list without list' unless clubs.is_a?(Array)

      entry = clubs.filter_map { |raw| clean_club(raw) }.find { |item| item[:club] == club_id }
      # listed but with an unexpected field: change nothing (no removal because of a validation rule or a configuration mismatch)
      raise Ghostnode::SiteApi::Untrusted, 'club.list entry invalid' if entry.nil? && clubs.any? { |raw| raw.is_a?(Hash) && raw['club'] == club_id }

      entry
    end

    def fetch_all
      entries = []
      present = []
      after = 0
      MAX_PAGES.times do
        answer = Ghostnode::SiteApi.call('club.list', { 'after' => after, 'limit' => 100 })
        raise Ghostnode::SiteApi::Untrusted, 'club.list without list' unless answer['clubs'].is_a?(Array)

        entries.concat(answer['clubs'].filter_map { |raw| clean_club(raw) })
        present.concat(answer['clubs'].filter_map { |raw| raw['club'] if raw.is_a?(Hash) && raw['club'].is_a?(Integer) })
        nxt = answer['next']
        return [entries.uniq { |entry| entry[:club] }, present.uniq] if nxt.nil?
        raise Ghostnode::SiteApi::Untrusted, 'club.list cursor' unless nxt.is_a?(Integer) && nxt > after

        after = nxt
      end
      raise Ghostnode::SiteApi::Untrusted, 'club.list too long' # incomplete: the caller never removes anything on this
    end

    def fetch_events(club_id)
      answer = Ghostnode::SiteApi.call('club.events', { 'club' => club_id })
      raise Ghostnode::SiteApi::Untrusted, 'club.events without list' unless answer['events'].is_a?(Array) && [true, false].include?(answer['eligible'])

      [answer['eligible'], answer['events'].filter_map { |raw| clean_event(raw) }]
    end

    # strict field check; everything that is not exactly as expected is dropped (nil)
    def clean_club(raw)
      return nil unless raw.is_a?(Hash) && raw['club'].is_a?(Integer) && raw['club'].positive? && raw['slug'].is_a?(String) && SLUG_RE.match?(raw['slug'])

      url = clean_url(raw['url'], site: true)
      return nil unless url && raw['name'].is_a?(String) && raw['name'].strip.size >= 3

      { club: raw['club'], slug: raw['slug'], name: text(raw['name'], NAME_MAX), descr: text(raw['descr'].to_s, 300), url: url,
        lang: LANGS.include?(raw['lang']) ? raw['lang'] : nil, avatar: clean_url(raw['avatar'], optional: true), banner: clean_url(raw['banner'], optional: true) }
    end

    def clean_event(raw)
      return nil unless raw.is_a?(Hash) && raw['event'].is_a?(Integer) && raw['event'].positive? && raw['starts'].is_a?(Integer) && raw['ends'].is_a?(Integer)
      return nil unless raw['title'].is_a?(String) && raw['title'].strip.size >= 3 && %w(active cancelled).include?(raw['status'])

      url = clean_url(raw['url'], site: true)
      return nil unless url

      { event: raw['event'], title: text(raw['title'], 80), descr: text(raw['descr'].to_s, 500), place: text(raw['place'].to_s, 160),
        starts: raw['starts'], ends: raw['ends'], status: raw['status'], url: url }
    end

    # https address without login part and without control characters; nil when invalid (optional: '' is allowed and gives nil, too).
    # site: true = links that end up in posts and bios: only to the website itself (host of GHOSTSOZIALS_SITE_URL or OIDC_ISSUER).
    def clean_url(value, optional: false, site: false)
      return nil if value.nil? || (optional && value == '')
      return nil unless value.is_a?(String) && value.size <= 400 && !CONTROL_RE.match?(value) && !value.match?(/\s/)

      uri = Addressable::URI.parse(value)
      return nil unless uri.userinfo.nil? && uri.scheme == 'https' && uri.host.present?
      return nil if site && !site_hosts.include?(uri.normalized_host)

      uri.normalize.to_s
    rescue Addressable::URI::InvalidURIError
      nil
    end

    def site_hosts
      [Ghostnode::SiteApi.config.url, ENV.fetch('OIDC_ISSUER', nil)].filter_map do |value|
        uri = Addressable::URI.parse(value.to_s)
        uri.normalized_host if uri.scheme == 'https' && uri.host.present?
      rescue Addressable::URI::InvalidURIError
        nil
      end.uniq
    end

    # --- text --------------------------------------------------------------------------------------------------------

    # club texts come from members of the website: no control characters, no @mentions, no #hashtags, no foreign links in what we post
    def text(value, max)
      value.to_s.gsub(CONTROL_RE, ' ').gsub(URL_RE, '').tr('@', "\uFF20").tr("#\uFF03", "\u266F\u266F").squeeze(' ').strip[0, max].to_s
    end

    def truncate(value, max)
      value.size > max ? "#{value[0, max - 1].rstrip}…" : value
    end

    def bio(entry)
      tail = "\n\nClub auf GhostNode: #{entry[:url]}"
      "#{truncate(entry[:descr], [NOTE_MAX - tail.size, 0].max)}#{tail}".strip
    end

    def when_text(event)
      from = Time.at(event[:starts]).in_time_zone(ZONE)
      to = Time.at(event[:ends]).in_time_zone(ZONE)
      range = to.to_date == from.to_date ? "#{from.strftime('%d.%m.%Y %H:%M')} – #{to.strftime('%H:%M')}" : "#{from.strftime('%d.%m.%Y %H:%M')} – #{to.strftime('%d.%m.%Y %H:%M')}"
      "#{range} (#{from.strftime('%Z')})"
    end

    def event_text(event)
      cancelled = event[:status] == 'cancelled'
      lines = [cancelled ? "❌ Abgesagt: #{event[:title]}" : "📅 #{event[:title]}", "🕒 #{when_text(event)}"]
      lines << "📍 #{event[:place]}" if event[:place].present?
      footer = "\n\n#{event[:url]}"
      body = lines.join("\n")
      room = STATUS_MAX - body.size - footer.size - 2
      body += "\n\n#{truncate(event[:descr], room)}" if !cancelled && event[:descr].present? && room > 20
      "#{body}#{footer}"
    end

    # --- account -----------------------------------------------------------------------------------------------------

    def publish(entry)
      rec = Ghostnode::ClubAccount.find_by(club_id: entry[:club])
      rec ||= create_account(entry)
      return unless rec

      account = rec.account
      return if account.nil? # deleted by an admin: never recreated under the same link

      revive(rec, account) if rec.removed?
      return if account.suspended? # a moderator suspended it: the sync never undoes that

      update_profile(rec, account, entry)
      sync_events(account, entry)
    end

    def create_account(entry)
      account = nil
      [username_for(entry), "club_#{entry[:club]}"].uniq.each do |name|
        next if name.blank? || Account.find_local(name)

        account = Account.create!(username: name, display_name: entry[:name], note: bio(entry), actor_type: 'Service', locked: false,
                                  discoverable: true, indexable: true, hide_collections: true)
        break
      rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
        account = nil
      end
      unless account
        audit('club.account_skipped', "club:#{entry[:club]}", { 'club' => entry[:club] }, level: 'warn')
        return nil
      end
      rec = Ghostnode::ClubAccount.create!(club_id: entry[:club], account_id: account.id, slug: entry[:slug])
      audit('club.account_created', "club:#{entry[:club]}", { 'club' => entry[:club], 'account' => account.id })
      rec
    end

    def username_for(entry)
      "club_#{entry[:slug].tr('-', '_')}"[0, Account::USERNAME_LENGTH_LIMIT]
    end

    # only a suspension that the sync made itself (state 'removed') is lifted; 'removed_mod' = it was already suspended by a moderator
    def revive(rec, account)
      if account.suspended? && rec.state == 'removed'
        account.unsuspend!
        UnsuspendAccountService.new.call(account)
      end
      rec.update!(state: 'active', fingerprint: '')
      audit('club.account_restored', "club:#{rec.club_id}", { 'club' => rec.club_id, 'account' => account.id })
    end

    def update_profile(rec, account, entry)
      print = Digest::SHA256.hexdigest([entry[:name], bio(entry), entry[:avatar], entry[:banner]].join("\u0000"))
      return if rec.fingerprint == print

      account.update!(display_name: entry[:name], note: bio(entry))
      assign_image(account, :avatar_remote_url, entry[:avatar])
      assign_image(account, :header_remote_url, entry[:banner])
      account.save! if account.changed?
      ActivityPub::UpdateDistributionWorker.perform_async(account.id)
      rec.update!(fingerprint: print, slug: entry[:slug])
    end

    # images only through Request (private-address check, redirects checked, size limit); an unreadable image never stops the sync
    def assign_image(account, attribute, url)
      return if url.blank?

      account.public_send(:"#{attribute}=", url)
    rescue Mastodon::UnexpectedResponseError, Mastodon::HostValidationError, Mastodon::LengthValidationError, *Mastodon::HTTP_CONNECTION_ERRORS, Paperclip::Error => e
      Rails.logger.warn("ghostnode clubs: image skipped (#{e.class})")
    end

    # club gone from the website: suspend (federates the change), keep the link so that it can come back
    def remove(club_id)
      rec = Ghostnode::ClubAccount.find_by(club_id: club_id)
      return if rec.nil? || rec.removed?

      account = rec.account
      return rec.update!(state: 'removed_mod') if account.nil?

      if account.suspended?
        rec.update!(state: 'removed_mod') # a moderator was first: a later revive must not lift that suspension
      else
        account.suspend!(origin: :local, block_email: false)
        SuspendAccountService.new.call(account)
        rec.update!(state: 'removed')
      end
      audit('club.account_removed', "club:#{club_id}", { 'club' => club_id, 'account' => account.id })
    end

    # --- events ------------------------------------------------------------------------------------------------------

    def sync_events(account, entry)
      eligible, events = fetch_events(entry[:club])
      unless eligible
        remove(entry[:club]) # the website just switched it off between the two calls
        return
      end

      now = Time.now.to_i
      seen = events.to_set { |event| event[:event] }
      new_posts = 0
      events.each do |event|
        known = Ghostnode::ClubEvent.find_by(club_id: entry[:club], event_id: event[:event])
        if known
          update_post(account, known, event, entry)
        elsif event[:status] == 'active' && event[:ends] > now && new_posts < MAX_NEW_POSTS
          new_posts += 1 if create_post(account, event, entry)
        end
      end
      Ghostnode::ClubEvent.where(club_id: entry[:club]).where.not(event_id: seen.to_a).find_each { |known| drop_event(known, now) }
    end

    def status_options(entry)
      { visibility: :public, language: entry[:lang], allowed_mentions: [], with_rate_limit: false }
    end

    def create_post(account, event, entry)
      status = PostStatusService.new.call(account, status_options(entry).merge(text: event_text(event)))
      return false unless status&.persisted?

      Ghostnode::ClubEvent.create!(club_id: entry[:club], event_id: event[:event], status_id: status.id, ends_at: Time.at(event[:ends]).utc, fingerprint: event_print(event))
      true
    rescue PostStatusService::UnexpectedMentionsError, ActiveRecord::RecordInvalid => e
      Rails.logger.warn("ghostnode clubs: event post skipped (#{e.class})")
      false
    end

    def update_post(account, known, event, entry)
      print = event_print(event)
      return if known.fingerprint == print

      status = known.status
      if status.nil? || status.discarded?
        known.update!(fingerprint: print) # somebody deleted the post: it stays deleted
        return
      end
      begin
        UpdateStatusService.new.call(status, account.id, text: event_text(event), language: entry[:lang])
      rescue UpdateStatusService::NoChangesSubmittedError
        nil
      end
      known.update!(fingerprint: print, ends_at: Time.at(event[:ends]).utc)
    end

    # event no longer listed: future/running event -> deleted, made members-only or removed on the website -> post deleted;
    # ended event -> the post stays, the link is forgotten
    def drop_event(known, now)
      if known.ends_at.to_i > now
        status = known.status
        RemoveStatusService.new.call(status, redraft: false) if status && !status.discarded?
      end
      known.destroy!
    end

    def event_print(event)
      Digest::SHA256.hexdigest(event_text(event) + event[:ends].to_s)
    end

    def audit(action, target, meta, level: 'info')
      Ghostnode::Audit.write(action: action, target: target, meta: meta, level: level)
    end
  end
end
