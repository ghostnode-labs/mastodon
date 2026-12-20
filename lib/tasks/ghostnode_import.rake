# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode (R6a): import of GhostPictures (Pixelfed) into GhostSocials. Configuration only from the environment, see
# Ghostnode::PixelfedImport::Config. Rake would swallow --dry-run as its own option, so the mode is an argument:
#   bin/rails ghostnode:import:pixelfed            dry run (default, writes nothing)
#   bin/rails 'ghostnode:import:pixelfed[run]'     real run (repeatable, resumable); ONLY_SUB=<GhostID> limits it to one person
namespace :ghostnode do
  namespace :import do
    desc 'Import GhostPictures (Pixelfed) as archive posts, albums, follows and direct messages; argument "run" writes, default is a dry run'
    task :pixelfed, [:mode] => :environment do |_task, args|
      mode = args[:mode].to_s == 'run' ? :run : :dry_run
      abort 'mode must be empty (dry run) or "run"' unless [nil, '', 'run', 'dry-run'].include?(args[:mode])
      result = Ghostnode::PixelfedImport::Runner.import(mode: mode)
      exit 1 if result.errors.any? && mode == :run
    rescue Ghostnode::PixelfedImport::Error => e
      abort "ghostnode:import:pixelfed stopped: #{e.message}"
    end

    desc 'List (set) or remove (remove) the GhostPictures actors in alsoKnownAs of the mapped accounts (precondition of the Move); DRY_RUN=1 only counts'
    task :pixelfed_aliases, [:op] => :environment do |_task, args|
      Ghostnode::PixelfedImport::Runner.aliases((args[:op].presence || 'set').to_sym, dry_run: ENV['DRY_RUN'] == '1')
    rescue Ghostnode::PixelfedImport::Error => e
      abort "ghostnode:import:pixelfed_aliases stopped: #{e.message}"
    end

    desc 'Write old GhostPictures paths and their new addresses (old<TAB>new) to a file for the redirect'
    task :pixelfed_redirects, [:path] => :environment do |_task, args|
      abort 'give a target file: ghostnode:import:pixelfed_redirects[/path/redirects.tsv]' if args[:path].blank?
      Ghostnode::PixelfedImport::Runner.redirects(args[:path])
    end

    desc 'Numbers of the import (mapped rows, last run)'
    task pixelfed_status: :environment do
      Ghostnode::PixelfedImport::Runner.status
    end
  end
end
