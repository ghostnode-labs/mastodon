# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5c): the media files of marked posts are delivered ONLY through the gate.
#
# Variant "move" (chosen): when a post is marked (or created marked) the files of its attachments move from the public storage
# (public/system, served by the web server) to a private root outside public/ (ENV GHOSTSOZIALS_PRIVATE_MEDIA_ROOT); when it is
# unmarked they move back. media_attachments.ghostnode_private says where the files lie; the Paperclip path (config/initializers/
# paperclip.rb) follows that column, so every other piece of Mastodon (processing, deleting, pruning) finds the files at the right place.
# The move is copy -> flag -> delete the source after the commit (nothing is lost when the transaction rolls back; the copy is
# removed then). Why not a separate Paperclip path for marked posts only: the mark can change after the upload, a path derived from
# the mark would point to the wrong place in between.
#
# Delivery: Ghostnode::PrivateMediaController answers GET /gn/m/<id>/<file|thumb>/<style>/<exp>/<viewer>/<sig>. The signature is an
# HMAC-SHA256 over id, kind, style, expiry and the viewer (key: ENV GHOSTSOZIALS_MEDIA_SECRET, else derived from SECRET_KEY_BASE
# with HKDF), the expiry is at most .ttl seconds ahead (ENV GHOSTSOZIALS_PRIVATE_MEDIA_TTL, default 300, 60..300). The controller asks the gate for that viewer, fresh, fail closed; without it
# (wrong or expired signature, no gate, panic, website unreachable) the answer is 404. Only then it answers X-Accel-Redirect to an
# internal web server location (ENV GHOSTSOZIALS_PRIVATE_MEDIA_INTERNAL, default /gn-private) that has the private root as alias.
# Only file-system storage is supported (not S3 / Swift / Azure): with another storage marking a post that has media fails (422).
module Ghostnode
  module PrivateMedia
    TTL = 300 # default: seconds a signed address stays valid (the maximum accepted by the check, too); see .ttl
    TTL_RANGE = (60..300) # never longer than the default: a leaked address ends soon
    GATE_CACHE_SECONDS = 15
    KINDS = { 'f' => :file, 't' => :thumbnail }.freeze
    SAFE_PATH_RE = %r{\A[A-Za-z0-9._/-]+\z}
    SIG_RE = /\A[A-Za-z0-9_-]{43}\z/
    STYLE_RE = /\A[a-z_]{1,16}\z/
    CONTEXT = 'ghostnode-private-media-v1'

    # the files cannot be moved (storage is not the local file system, or no private root is configured)
    class Unavailable < Mastodon::ValidationError; end

    module_function

    # --- configuration --------------------------------------------------------------------------

    # absolute private root, never below public/; nil = not configured
    def root(env = ENV)
      value = env['GHOSTSOZIALS_PRIVATE_MEDIA_ROOT'].to_s.strip
      value = Rails.root.join('tmp', 'ghostnode_private_media').to_s if value.empty? && !Rails.env.production?
      return nil if value.empty? || !value.start_with?('/') || value.include?('..')

      expanded = File.expand_path(value)
      return nil if expanded == '/' || expanded == Rails.public_path.to_s || expanded.start_with?("#{Rails.public_path}/")

      expanded
    end

    def internal_prefix(env = ENV)
      value = env['GHOSTSOZIALS_PRIVATE_MEDIA_INTERNAL'].to_s.strip
      %r{\A/[A-Za-z0-9_-]{1,64}\z}.match?(value) ? value : '/gn-private'
    end

    # R5d: seconds a signed address stays valid - ENV GHOSTSOZIALS_PRIVATE_MEDIA_TTL, default 300, clamped to 60..300
    # (a longer life only lengthens how long a leaked address works; older settings above 300 count as 300)
    def ttl(env = ENV)
      raw = env['GHOSTSOZIALS_PRIVATE_MEDIA_TTL'].to_s.strip
      return TTL unless /\A[0-9]{1,9}\z/.match?(raw)

      raw.to_i.clamp(TTL_RANGE.begin, TTL_RANGE.end)
    end

    def filesystem?
      Paperclip::Attachment.default_options[:storage] == :filesystem
    end

    def available?
      filesystem? && !root.nil?
    end

    # --- signing --------------------------------------------------------------------------------

    def secret(env = ENV)
      explicit = env['GHOSTSOZIALS_MEDIA_SECRET'].to_s
      return explicit if explicit.length >= 32

      Rails.application.secret_key_base.to_s
    end

    def key
      OpenSSL::KDF.hkdf(secret, salt: '', info: CONTEXT, length: 32, hash: 'SHA256')
    end

    def sign(id, kind, style, exp, viewer)
      Base64.urlsafe_encode64(OpenSSL::HMAC.digest('SHA256', key, "#{id}|#{kind}|#{style}|#{exp}|#{viewer}"), padding: false)
    end

    # path of the signed address for the viewer (Account or id); kind 'f' (file) / 't' (thumbnail)
    def path(media, kind, style, viewer, now: Time.now.to_i)
      viewer_id = viewer.respond_to?(:id) ? viewer.id : viewer.to_i
      exp = now + ttl
      "/gn/m/#{media.id}/#{kind}/#{style}/#{exp}/#{viewer_id}/#{sign(media.id, kind, style, exp, viewer_id)}"
    end

    def signature_ok?(id, kind, style, exp, viewer, sig, now: Time.now.to_i)
      return false unless SIG_RE.match?(sig.to_s) && KINDS.key?(kind.to_s) && STYLE_RE.match?(style.to_s)

      exp = exp.to_i
      return false if exp < now || exp > now + ttl

      ActiveSupport::SecurityUtils.secure_compare(sign(id.to_i, kind, style, exp, viewer.to_i), sig.to_s)
    rescue
      false
    end

    # --- delivery -------------------------------------------------------------------------------

    # the check behind the controller: -> [path below the private root, content type] or nil (404). Never raises.
    def resolve(id, kind, style, exp, viewer, sig, now: Time.now.to_i, cache_gate: false)
      return nil unless signature_ok?(id, kind, style, exp, viewer, sig, now: now)

      account = Account.local.find_by(id: viewer.to_i)
      return nil unless account && !account.suspended? && account.user.present? && !account.user.disabled?
      return nil unless gate_open?(account, cache: cache_gate) # fail closed (panic, 18+ off, website unreachable ...)

      media = MediaAttachment.find_by(id: id.to_i)
      return nil unless media&.ghostnode_private? && marked_status?(media) && !Status.unscoped.where(id: media.status_id).where.not(deleted_at: nil).exists? # R5e: nothing of a removed or held post
      return nil unless visible_to?(media, account) # X4: author, blocks and visibility are looked at again at every fetch
      return refetch(media) if media.needs_redownload? # R5e

      attachment = media.public_send(KINDS.fetch(kind.to_s))
      return nil unless attachment.present? && (style.to_s == 'original' || attachment.styles.key?(style.to_sym))

      file = attachment.path(style.to_sym).to_s
      base = root
      return nil if base.nil? || !file.start_with?("#{base}/") || !File.file?(file)

      real = File.realpath(file)
      return nil unless real.start_with?("#{File.realpath(base)}/")

      relative = file.delete_prefix("#{base}/")
      return nil unless SAFE_PATH_RE.match?(relative) && relative.split('/').none? { |part| part.empty? || part.start_with?('.') }

      [relative, Rack::Mime.mime_type(File.extname(file), 'application/octet-stream')]
    rescue
      nil
    end

    # X4: may this person see the post of the file right now? Author not suspended or deleted, no block in either direction and the
    # visibility of the post (StatusPolicy). Staff who handle a report that contains the post keep seeing it (they need it to decide).
    def visible_to?(media, account)
      status = Status.unscoped.find_by(id: media.status_id)
      return false if status.nil?
      return true if account.user&.role&.can?(:manage_reports) && Report.exists?(['? = ANY (status_ids)', status.id])

      author = status.account
      return false if author.nil? || author.unavailable?
      return false if author.id != account.id && (account.blocking?(author) || author.blocking?(account))

      Ghostnode::AdultView.internal { StatusPolicy.new(account, status).show? }
    end

    # R5e: a file of another server that is not cached (any more) is fetched again into the private storage; 404 until then
    def refetch(media)
      RedownloadMediaWorker.perform_async(media.id) unless DomainBlock.reject_media?(media.account&.domain)
      nil
    end

    # R5d: the gate for one viewer. Without cache: fresh every time. With cache (the controller: one page can load dozens of files):
    # the positive AND the negative answer per viewer are kept for GATE_CACHE_SECONDS (15, the same bound the gate itself uses for
    # its short answers). A panic still wins quickly: the global state (panic / 18+ off / website degraded, cached 5 s by the gate
    # itself) is read on EVERY request before any cached "yes" is used, so a cached yes lives at most 5 s into a panic; a single
    # person losing the right (ban, role change, age) can keep seeing files for up to 15 s - never longer, and the signed address
    # is short-lived anyway. Any error (cache, website, state) = deny, nothing is cached then.
    def gate_open?(account, cache: false)
      return Ghostnode::Gate.adult?(account) unless cache
      return false if Ghostnode::Gate.adult_off?

      # the key carries the gate's epochs: user.changed (ban, 18+ revoked) / state.changed make an earlier answer unreachable at once
      key = "ghostnode:private_media:gate:#{Ghostnode::Gate.cache_epoch(Ghostnode::Gate.adult_sub_for(account))}:#{account.id}"
      cached = Rails.cache.read(key)
      return cached == 'y' unless cached.nil?

      allowed = Ghostnode::Gate.adult?(account) == true
      Rails.cache.write(key, allowed ? 'y' : 'n', expires_in: GATE_CACHE_SECONDS.seconds)
      allowed
    rescue
      false
    end

    def marked_status?(media)
      media.status_id.present? && Status.unscoped.exists?(id: media.status_id, adult_mark: true)
    end

    # --- moving the files -----------------------------------------------------------------------

    # all paths of an attachment record at the place its flag says: { path => true }
    def paths(media)
      %i(file thumbnail).flat_map do |name|
        attachment = media.public_send(name)
        next [] if attachment.blank?

        (attachment.styles.keys + [:original]).uniq.filter_map { |style| attachment.path(style).to_s.presence }
      end.uniq
    end

    # the files of every attachment of the post lie where the mark says (marked = private). Idempotent.
    def sync_status(status)
      want = status.adult_mark? || false
      # R5e: also the cached files of posts of other servers
      MediaAttachment.where(status_id: status.id).where.not(ghostnode_private: want).find_each { |media| sync(media, want) }
      refresh_loaded(status, want)
    end

    # the attachments the caller already holds in memory (PostStatusService / UpdateStatusService render them right after the
    # save) take the new place too, without becoming dirty - otherwise the answer to the author would carry the old address
    def refresh_loaded(status, want)
      association = status.association(:media_attachments)
      return unless association.loaded?

      association.target.each do |media|
        next unless media.has_attribute?(:ghostnode_private) && media.ghostnode_private? != want

        media.ghostnode_private = want
        media.clear_attribute_changes([:ghostnode_private])
      end
    end

    # moves the files of one attachment to the private (want = true) or the public storage and sets the flag.
    # R5d: under a row lock (SELECT ... FOR UPDATE on the attachment, held until the surrounding transaction ends - the source files are
    # deleted only after that commit), so two moves of the same attachment (mark and unmark at the same time, an edit and the sweep) can
    # never interleave; the real place is read again under the lock, a caller holding a stale copy in memory changes nothing.
    def sync(media, want)
      MediaAttachment.transaction do
        current = MediaAttachment.lock.where(id: media.id).pick(:ghostnode_private)
        next if current.nil? # deleted meanwhile

        media.ghostnode_private = current # the real place (the in-memory flag may be stale)
        media.clear_attribute_changes([:ghostnode_private])
        next if current == want

        # R5e: without a private storage a cached copy of another server is dropped instead of staying public
        want && !media.local? && !available? ? drop_cache(media) : move_files(media, want)
      end
    end

    def drop_cache(media)
      media.file = nil
      media.thumbnail = nil
      media.save(validate: false)
      media.update_columns(ghostnode_private: true)
    end

    def move_files(media, want)
      raise Unavailable, 'private media storage not available' unless available?

      from = paths(media)
      media.ghostnode_private = want
      to = paths(media)
      media.ghostnode_private = !want
      pairs = from.zip(to).select { |source, _| File.file?(source) }
      copied = []
      begin
        pairs.each do |source, target|
          FileUtils.mkdir_p(File.dirname(target), mode: 0o750)
          FileUtils.cp(source, target)
          File.chmod(File.stat(source).mode & 0o7777, target)
          copied << target
          raise Unavailable, 'copy incomplete' unless File.size(source) == File.size(target)
        end
        media.update_columns(ghostnode_private: want)
      rescue
        copied.each { |target| remove_file(target) }
        media.ghostnode_private = !want
        raise
      end

      sources = pairs.map(&:first)
      transaction = ActiveRecord::Base.current_transaction
      transaction.after_commit { sources.each { |source| remove_file(source) } }
      transaction.after_rollback { copied.each { |target| remove_file(target) } }
    end

    # deletes the file and the directories that became empty (never the storage roots themselves)
    def remove_file(path)
      FileUtils.rm_f(path)
      Rails.logger.warn('ghostnode private media: a file could not be removed; Ghostnode::PrivateMedia.sweep retries') if File.exist?(path)
      stop = [root.to_s, File.expand_path(Rails.configuration.x.file_storage_root_path.to_s.sub(':rails_root', Rails.root.to_s))]
      dir = File.dirname(path)
      8.times do
        break if stop.include?(dir) || !Dir.exist?(dir) || !Dir.empty?(dir)

        Dir.rmdir(dir)
        dir = File.dirname(dir)
      end
    rescue SystemCallError
      nil
    end

    # attachments whose place does not match the mark of their post (an earlier move failed) - run from the console / a rake task
    def sweep(limit: 500)
      moved = 0
      Status.unscoped.where(id: MediaAttachment.where.not(status_id: nil).where(ghostnode_private: false).select(:status_id), adult_mark: true)
        .limit(limit).find_each do |status|
        ActiveRecord::Base.transaction { sync_status(status) }
        moved += 1
      end
      Status.unscoped.where(id: MediaAttachment.where(ghostnode_private: true).select(:status_id), adult_mark: false)
        .limit(limit).find_each do |status|
        ActiveRecord::Base.transaction { sync_status(status) }
        moved += 1
      end
      moved + remove_public_leftovers(limit: limit)
    end

    # files of flagged attachments that are still in the PUBLIC storage (the source could not be deleted after the move: crash
    # between commit and delete, wrong permissions) - they would be served by the web server without the gate. Deletes them.
    def remove_public_leftovers(limit: 500)
      removed = 0
      MediaAttachment.where(ghostnode_private: true).order(id: :desc).limit(limit).each do |media|
        media.ghostnode_private = false
        leftovers = paths(media).select { |path| File.file?(path) }
        media.ghostnode_private = true
        next if leftovers.empty?

        leftovers.each { |path| remove_file(path) }
        removed += 1
      end
      removed
    end
  end
end
