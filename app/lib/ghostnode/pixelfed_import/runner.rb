# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (R6a): what the rake tasks (lib/tasks/ghostnode_import.rake) do. Kept out of the rake file so it can be tested.
# Output: numbers and codes only, never contents of posts, messages or names.
module Ghostnode
  module PixelfedImport
    module Runner
      module_function

      # mode :dry_run (default, writes nothing) or :run. Returns the Importer::Result.
      def import(mode: :dry_run, env: ENV, source: nil, out: $stdout, media_root: nil)
        config = Config.from_env(env).validate!
        source ||= MariadbSource.new(config)
        importer = Importer.new(
          source: source, media_root: media_root || config.media_root, dry_run: mode != :run, only_sub: env['ONLY_SUB'],
          allow_missing_media: env['ALLOW_MISSING_MEDIA'] == '1'
        )
        result = importer.run
        audit(result) unless result.dry_run
        print_result(result, out)
        result
      end

      # one audit line per real run: numbers only
      def audit(result)
        meta = result.counts.slice(:profiles_mapped, :statuses_imported, :media_imported, :albums_imported, :follows_imported, :dm_messages_imported, :failures, :conflicts).transform_keys(&:to_s)
        Ghostnode::Audit.write(action: 'pixelfed_import.run', target: 'pixelfed', meta: meta)
      end

      def print_result(result, out)
        out.puts(result.dry_run ? 'DRY RUN - nothing was written' : 'REAL RUN')
        result.counts.each { |key, value| out.puts format('  %-40s %d', key, value) }
        out.puts "Conflicts and failures (codes only): #{result.errors.size}"
        result.errors.first(50).each { |error| out.puts "  #{error['kind']} #{error['src_id']} #{error['code']}" }
        out.puts '  ...' if result.errors.size > 50
      end

      # set / remove the Pixelfed actors of all mapped accounts in alsoKnownAs (the precondition of the Move). Returns the number of accounts changed.
      def aliases(op, env: ENV, out: $stdout, dry_run: false)
        raise ConfigError, 'GHOSTNODE_PIXELFED_HOST is missing or not a plain host name' if Alias.host(env).nil?
        raise ConfigError, 'op must be set or remove' unless %i(set remove).include?(op)

        changed = 0
        Ghostnode::ImportMap.where(source: SOURCE, kind: 'profile').distinct.pluck(:target_id).each do |account_id|
          account = Account.find_by(id: account_id)
          next if account.nil? || account.unavailable?
          next if env['ONLY_ACCOUNT'].present? && env['ONLY_ACCOUNT'] != account.id.to_s

          before = account.also_known_as
          after = Alias.actors_of(account, env).then { |actors| op == :set ? (before + actors).uniq : before - actors }
          next if before == after

          Alias.apply!(account, op, env) unless dry_run
          Ghostnode::Audit.write(action: 'pixelfed_import.alias', target: "account:#{account.id}", meta: { 'op' => op.to_s }) unless dry_run
          changed += 1
        end
        out.puts "#{dry_run ? 'would change' : 'changed'} #{changed} account(s) (#{op})"
        changed
      end

      # Old GhostPictures paths -> new addresses, one per line "old<TAB>new" (for the redirect of pixel.<domain> after the cutover).
      def redirects(path, env: ENV, out: $stdout)
        count = 0
        File.open(path, 'w', 0o640) do |file|
          Ghostnode::ImportMap.where(source: SOURCE, kind: 'status').find_each do |entry|
            status = Status.unscoped.find_by(id: entry.target_id)
            profile = Ghostnode::ImportMap.find_by(source: SOURCE, kind: 'profile', target_id: status&.account_id)
            next if status.nil? || profile.nil?

            file.puts "/p/#{profile.label}/#{entry.src_id}\t#{ActivityPub::TagManager.instance.url_for(status)}"
            count += 1
          end
          Ghostnode::ImportMap.where(source: SOURCE, kind: 'collection').find_each do |entry|
            album = GhostAlbum.find_by(id: entry.target_id)
            next if album.nil?

            file.puts "/c/#{entry.src_id}\t#{Ghostnode::AlbumUris.instance.album_url(album)}"
            count += 1
          end
        end
        out.puts "#{count} redirect(s) written"
        count
      end

      def status(out: $stdout)
        out.puts 'Mapped rows:'
        Ghostnode::ImportMap.where(source: SOURCE).group(:kind).count.sort.each { |kind, n| out.puts format('  %-16s %d', kind, n) }
        run = Ghostnode::ImportRun.where(source: SOURCE).order(:id).last
        out.puts(if run
                   "Last run: ##{run.id} #{run.finished_at ? 'finished' : 'NOT finished'}, #{run.counts.size} counters, #{run.error_codes.size} error code(s)"
                 else
                   'No run yet'
                 end)
      end
    end
  end
end
