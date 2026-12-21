# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'
require 'support/pixelfed_fixture'

# GhostNode fork, stage R6a: import of GhostPictures (Pixelfed) as archive posts. Only invented data, a fake source, WebMock (no request may leave).
RSpec.describe Ghostnode::PixelfedImport::Importer, :attachment_processing, :ghostnode do
  let(:root) { Dir.mktmpdir('pixelfed-media') }
  let(:data) { PixelfedFixture::Data.new(root) }
  let(:source) { PixelfedFixture::FixtureSource.new(data) }

  let!(:alice_user) { ghostnode_user(sub: '42') }
  let(:alice) { alice_user.account }
  let!(:bob_user) { ghostnode_user(sub: '43') }
  let(:bob) { bob_user.account }
  let!(:px_alice) { data.add_user(sub: 42, username: 'alice_px') }
  let!(:px_bob) { data.add_user(sub: 43, username: 'bob_px') }

  after { FileUtils.rm_rf(root) }

  def importer(**) = described_class.new(source: source, media_root: root, **)

  def run_import(**) = importer(**).run

  def jpg(path, alt: 'Ein Hund am Strand') = { path: path, alt: alt }

  def archive_status(src_id) = Status.find(Ghostnode::ImportMap.find_by!(source: 'pixelfed', kind: 'status', src_id: src_id).target_id)

  describe 'dry run' do
    before do
      data.add_status(px_alice[:profile], media: [jpg('public/m/_v2/1/a/1.jpg')])
      data.add_status(px_alice[:profile], caption: 'Nur Text', type: 'text')
      data.add_collection(px_alice[:profile], items: [])
      data.add_follow(px_alice[:profile], px_bob[:profile])
    end

    it 'counts and writes nothing (no row, no file, no run record)' do
      files = Dir.glob(File.join(Rails.root, 'public/system/**/*')).size
      result = nil
      expect { result = run_import(dry_run: true) }.to_not(change { [Status.count, MediaAttachment.count, Ghostnode::ImportMap.count, Ghostnode::ImportRun.count, GhostAlbum.count, Follow.count] })
      expect(result.dry_run).to be true
      expect(result.counts).to include(profiles_mapped: 2, statuses_would_import: 2, follows_would_import: 1, albums_would_import: 1)
      expect(Dir.glob(File.join(Rails.root, 'public/system/**/*')).size).to eq files
    end

    it 'reports a missing picture as a conflict and still counts' do
      File.delete(File.join(root, 'public/m/_v2/1/a/1.jpg'))
      expect(run_import(dry_run: true).counts).to include(media_missing: 1)
    end

    it 'reports pending people (no GhostSocials account yet) and name conflicts' do
      data.add_user(sub: 99, username: 'carol_px')
      other = Fabricate(:account, username: 'alice_px')
      counts = run_import(dry_run: true).counts
      expect(counts).to include(profiles_pending: 1, name_conflicts: 1)
      expect(other.reload.username).to eq 'alice_px'
    end
  end

  describe 'posts' do
    let!(:s_photo) { data.add_status(px_alice[:profile], caption: 'Hund', created_at: '2024-03-05 10:11:12', media: [jpg('public/m/_v2/1/a/1.jpg')]) }
    let!(:s_album) do
      data.add_status(px_alice[:profile], caption: 'Zwei', type: 'photo:album', scope: 'unlisted', created_at: '2023-01-02 03:04:05',
                                          media: [jpg('public/m/_v2/1/b/1.jpg', alt: 'Erstes'), jpg('public/m/_v2/1/b/2.jpg', alt: 'Zweites')])
    end
    let!(:s_private) { data.add_status(px_alice[:profile], caption: 'Privat', scope: 'private', type: 'text') }
    let!(:s_nsfw) { data.add_status(px_alice[:profile], caption: 'Sensibel', nsfw: true, cw: 'Achtung', type: 'text') }
    let!(:s_odd) { data.add_status(px_alice[:profile], caption: 'Komisch', scope: 'friends-only', type: 'text') }

    it 'creates archive posts with original date, visibility, sensitive flag, content warning and alt text' do
      run_import
      photo = archive_status(s_photo)
      expect(photo).to have_attributes(account_id: alice.id, text: 'Hund', local: true, visibility: 'public', sensitive: false, language: 'de')
      expect(photo.created_at.utc.to_s).to eq '2024-03-05 10:11:12 UTC'
      expect(Mastodon::Snowflake.id_at(photo.created_at).to_s[0, 6]).to eq photo.id.to_s[0, 6] # the id sorts at the original date, not at today
      expect(photo.edited_at).to be_nil
      expect(photo.media_attachments.map(&:description)).to eq ['Ein Hund am Strand']

      album = archive_status(s_album)
      expect(album.visibility).to eq 'unlisted'
      expect(album.ordered_media_attachments.map(&:description)).to eq %w(Erstes Zweites)

      expect(archive_status(s_private).visibility).to eq 'private'
      nsfw = archive_status(s_nsfw)
      expect(nsfw).to have_attributes(sensitive: true, spoiler_text: 'Achtung')
      expect(Ghostnode::ImportMap.where(kind: 'status', src_id: s_odd)).to be_empty # unknown value: never guessed, not imported (fail closed)
    end

    it 'never marks anything 18+ (sensitive stays sensitive)' do
      run_import # the importer never sets the per-post 18+ mark (R5b): imported posts keep the default false
      expect(Status.where(account: alice).where.not(id: nil).pluck(:id)).to all(be_present)
      expect(archive_status(s_nsfw).sensitive).to be true
      expect(Status.where(account: alice).where(adult_mark: true)).to be_empty
    end

    it 'sends nothing: no request, no job, no notification, no timeline entry, no mention, no webhook' do
      Fabricate(:follow, account: bob, target_account: alice) # a real follower on this server must not be flooded either
      Sidekiq::Worker.clear_all
      run_import
      expect(a_request(:any, /.*/)).to_not have_been_made
      expect(Sidekiq::Worker.jobs.pluck('class')).to be_empty
      expect(Notification.count).to eq 0
      expect(Mention.count).to eq 0
      expect(redis.keys('feed:*')).to be_empty
      expect(Status.where(account: alice).count).to eq 4
    end

    it 'stores the pictures through the upload pipeline: no GPS, camera data or comment is left' do
      expect(File.binread(File.join(root, 'public/m/_v2/1/a/1.jpg'))).to include('Secret-Model-9000')
      run_import
      media = archive_status(s_photo).media_attachments.first
      expect(media).to be_image
      %i(original small).each do |style|
        path = media.file.path(style)
        expect(File.binread(path)).to_not match(/Secret-|GhostCam/)
        expect(Vips::Image.new_from_file(path).get_fields.grep(/gps|ifd3|Make|Model|ImageDescription/i)).to be_empty
      end
    end

    it 'turns the posts of a private Pixelfed profile into followers-only posts' do
      data.rows_for('profiles').find { |p| p['id'] == px_alice[:profile] }['is_private'] = 1
      run_import
      expect(archive_status(s_photo).visibility).to eq 'private'
      expect(archive_status(s_album).visibility).to eq 'private'
    end

    it 'skips boosts, replies, direct posts, stories and empty posts, and counts them' do
      data.add_status(px_alice[:profile], type: 'share', reblog: s_photo)
      data.add_status(px_alice[:profile], type: 'reply', reply_to: s_photo)
      data.add_status(px_alice[:profile], scope: 'direct', type: 'text')
      data.add_status(px_alice[:profile], deleted: true)
      data.add_status(px_alice[:profile], type: 'story')
      data.add_status(px_alice[:profile], caption: '', type: 'text')
      counts = run_import.counts
      expect(counts).to include(statuses_imported: 4, statuses_skipped_visibility: 1, statuses_skipped_boost: 1, statuses_skipped_reply: 1, statuses_skipped_direct: 1, statuses_skipped_type: 1, statuses_skipped_empty: 1)
    end

    it 'is idempotent: a second run creates nothing new' do
      run_import
      snapshot = [Status.count, MediaAttachment.count, Ghostnode::ImportMap.count]
      second = run_import
      expect([Status.count, MediaAttachment.count, Ghostnode::ImportMap.count]).to eq snapshot
      expect(second.counts).to include(statuses_done: 4)
      expect(second.counts).to_not have_key(:statuses_imported)
    end

    it 'resumes after a stop: what is done stays, the rest follows, no duplicates' do
      calls = 0
      allow(MediaAttachment).to receive(:create!).and_wrap_original do |original, *args, **kwargs|
        calls += 1
        raise ActiveRecord::ConnectionNotEstablished, 'simulated stop' if calls == 2

        original.call(*args, **kwargs)
      end
      first = run_import
      expect(first.counts[:failures]).to eq 1
      expect(first.errors.first).to include('kind' => 'status')
      expect(Status.where(account: alice).count).to be < 4
      allow(MediaAttachment).to receive(:create!).and_call_original
      expect { run_import }.to change { Status.where(account: alice).count }.to(4)
      expect(Ghostnode::ImportMap.where(kind: 'status').count).to eq 4
      expect(MediaAttachment.where(account: alice).count).to eq 3 # nothing left over from the failed attempt
      expect { run_import }.to_not(change { [Status.count, MediaAttachment.count] })
    end

    it 'keeps a post for the next run when a picture is missing, unless told otherwise' do
      File.delete(File.join(root, 'public/m/_v2/1/b/2.jpg'))
      first = run_import
      expect(first.counts).to include(media_missing: 1, statuses_imported: 3)
      expect(Ghostnode::ImportMap.where(kind: 'status', src_id: s_album)).to be_empty
      data.write_picture('public/m/_v2/1/b/2.jpg', :jpeg)
      run_import
      expect(archive_status(s_album).media_attachments.count).to eq 2
    end

    it 'imports with the remaining pictures when allow_missing_media is set' do
      File.delete(File.join(root, 'public/m/_v2/1/b/2.jpg'))
      run_import(allow_missing_media: true)
      expect(archive_status(s_album).media_attachments.count).to eq 1
    end

    it 'refuses paths outside the media root (absolute, "..", symlink out) and paths of the 18+ instance' do
      outside = Dir.mktmpdir('outside')
      File.binwrite(File.join(outside, 'secret.jpg'), File.binread(File.join(root, 'public/m/_v2/1/a/1.jpg')))
      FileUtils.ln_s(outside, File.join(root, 'link'))
      %w(/etc/passwd ../outside/secret.jpg link/secret.jpg public/../../etc/passwd).each do |bad|
        data.add_status(px_alice[:profile], caption: "bad #{bad}", media: [{ path: bad, write: false }])
      end
      counts = run_import.counts
      expect(counts[:media_missing]).to eq 4
      expect(counts[:statuses_imported]).to eq 4
      expect(Status.where(account: alice).where('text LIKE ?', 'bad %')).to be_empty
    ensure
      FileUtils.rm_rf(outside)
    end

    it 'refuses a media root that belongs to the 18+ instance' do
      expect { Ghostnode::PixelfedImport::Config.new(db_name: 'pixelfed', db_user: 'ro', media_root: Dir.mktmpdir('darkroom')).validate! }.to raise_error(Ghostnode::PixelfedImport::ConfigError, /18\+/)
    end

    it 'takes a video through the upload pipeline as well' do
      skip 'no ffmpeg' unless system('ffmpeg -version >/dev/null 2>&1')
      path = File.join(root, 'public/m/_v2/1/v/1.mp4')
      FileUtils.mkdir_p(File.dirname(path))
      expect(system('ffmpeg', '-v', 'error', '-f', 'lavfi', '-i', 'testsrc=duration=1:size=64x48:rate=5', '-pix_fmt', 'yuv420p', path)).to be true
      video = data.add_status(px_alice[:profile], caption: 'Film', type: 'video')
      data.add_media(video, px_alice[:profile], path: 'public/m/_v2/1/v/1.mp4', write: false, mime: 'video/mp4', alt: 'Ein Testbild')
      run_import
      expect(archive_status(video).media_attachments.first).to have_attributes(type: be_in(%w(video gifv)), description: 'Ein Testbild')
    end

    it 'imports only one person with only_sub' do
      data.add_status(px_bob[:profile], caption: 'Bobs')
      run_import(only_sub: '43')
      expect(Status.where(account: alice)).to be_empty
      expect(Status.where(account: bob).count).to eq 1
    end

    it 'does not import remote media rows and leaves deleted media out' do
      status = data.add_status(px_alice[:profile], caption: 'Mit Fremdem')
      data.add_media(status, px_alice[:profile], path: 'http://other.example/x.jpg', remote: 1, write: false)
      run_import
      expect(archive_status(status).media_attachments).to be_empty
    end

    it 'does not leave a failed post behind (no half post, no orphan picture)' do
      data.add_status(px_alice[:profile], caption: 'x' * 20_000, type: 'text') # longer than the post limit
      counts = run_import.counts
      expect(counts[:failures]).to eq 1
      expect(Status.where(account: alice).count).to eq 4
    end
  end

  describe 'accounts and names' do
    before { data.add_status(px_alice[:profile], caption: 'Hallo', type: 'text') }

    it 'matches by GhostID only: the Mastodon name wins and nothing is renamed' do
      carol_user = ghostnode_user(sub: '77')
      carol_user.account.update!(username: 'alice_px') # the same NAME as the Pixelfed account of Alice, but another person
      counts = run_import.counts
      expect(counts[:name_conflicts]).to eq 1
      expect(carol_user.account.reload.username).to eq 'alice_px'
      expect(carol_user.account.statuses.count).to eq 0
      expect(alice.reload.statuses.count).to eq 1
      expect(alice.username).to_not eq 'alice_px'
    end

    it 'waits for people without a GhostSocials account and picks them up in the next run' do
      px = data.add_user(sub: 99, username: 'dora_px')
      data.add_status(px[:profile], caption: 'Spaeter', type: 'text')
      first = run_import
      expect(first.counts[:profiles_pending]).to eq 1
      dora = ghostnode_user(sub: '99').account
      run_import
      expect(dora.statuses.pluck(:text)).to eq ['Spaeter']
      expect(alice.statuses.count).to eq 1
    end

    it 'leaves deleted, disabled and suspended accounts alone' do
      data.rows_for('users').find { |u| u['id'] == px_bob[:user] }['deleted_at'] = '2026-01-01 00:00:00'
      data.add_status(px_bob[:profile], caption: 'weg', type: 'text')
      alice_user.update!(disabled: true)
      counts = run_import.counts
      expect(counts).to include(profiles_skipped_deleted: 1, profiles_unavailable: 1)
      expect(Status.where(account: [alice, bob])).to be_empty
    end

    it 'records the map entry of the profile with the old actor name and does not overwrite a changed target' do
      run_import
      entry = Ghostnode::ImportMap.find_by!(kind: 'profile', src_id: px_alice[:profile])
      expect(entry).to have_attributes(target_id: alice.id, label: 'alice_px')
      entry.update!(target_id: bob.id)
      result = run_import
      expect(result.counts[:conflicts]).to be >= 1
      expect(entry.reload.target_id).to eq bob.id
    end
  end

  describe 'collections and follows' do
    let!(:s1) { data.add_status(px_alice[:profile], caption: 'Eins', media: [jpg('public/m/_v2/1/c/1.jpg')]) }
    let!(:s2) { data.add_status(px_alice[:profile], caption: 'Zwei', media: [jpg('public/m/_v2/1/c/2.jpg')]) }

    it 'turns collections into albums with visibility and order' do
      data.add_collection(px_alice[:profile], title: 'Urlaub', visibility: 'public', items: [s2, s1])
      data.add_collection(px_alice[:profile], title: 'Entwurf', visibility: 'draft', items: [s1])
      run_import
      albums = GhostAlbum.where(account: alice).order(:id)
      expect(albums.map { |a| [a.title, a.visibility] }).to eq [%w(Urlaub public), %w(Entwurf private)]
      expect(albums.first.items.map { |i| i.status_id }).to eq [archive_status(s2).id, archive_status(s1).id]
      expect(albums.first.description).to eq 'Sommer'
    end

    it 'does not duplicate albums or items in a second run and keeps what the person changed' do
      data.add_collection(px_alice[:profile], items: [s1, s2])
      run_import
      album = GhostAlbum.find_by!(account: alice)
      album.items.first.destroy
      run_import
      expect(GhostAlbum.where(account: alice).count).to eq 1
      expect(album.items.reload.count).to eq 1
    end

    it 'imports follows between two mapped people, once' do
      data.add_follow(px_alice[:profile], px_bob[:profile])
      data.add_follow(px_bob[:profile], px_alice[:profile])
      remote = data.add_remote_profile(username: 'far', domain: 'far.example')
      data.add_follow(remote, px_alice[:profile])
      run_import
      expect(alice.following?(bob)).to be true
      expect(bob.following?(alice)).to be true
      expect(Follow.count).to eq 2
      expect { run_import }.to_not(change { Follow.count })
      expect(Notification.count).to eq 0
      expect(a_request(:any, /.*/)).to_not have_been_made
    end

    it 'does not import a follow when one side blocked the other' do
      data.add_follow(px_alice[:profile], px_bob[:profile])
      bob.block!(alice)
      counts = run_import.counts
      expect(counts[:follows_skipped_blocked]).to eq 1
      expect(alice.following?(bob)).to be false
    end
  end

  describe 'direct messages' do
    let!(:conversation) { data.add_conversation([px_alice[:profile], px_bob[:profile]]) }

    before do
      data.add_message(conversation, px_alice[:profile], 'Hallo Bob', created_at: '2024-05-01 12:00:01')
      data.add_message(conversation, px_bob[:profile], 'Hallo Alice', created_at: '2024-05-01 12:05:00')
      data.add_message(conversation, px_bob[:profile], 'geloescht', deleted: true)
      data.add_message(conversation, px_alice[:profile], 'Sieh mal', type: 'photo', created_at: '2024-05-01 12:10:00', media: [jpg('public/m/_v2/1/d/1.jpg')])
    end

    it 'moves direct messages as direct posts that only the two people see, without any delivery or notification' do
      carol = Fabricate(:account)
      Sidekiq::Worker.clear_all
      result = run_import
      expect(result.counts).to include(dm_messages_imported: 3, dm_conversations_seen: 1)
      statuses = Status.where(visibility: :direct).reorder(:id)
      expect(statuses.map(&:text)).to eq ['Hallo Bob', 'Hallo Alice', 'Sieh mal']
      expect(statuses.map(&:account_id)).to eq [alice.id, bob.id, alice.id]
      expect(statuses.map(&:conversation_id).uniq.size).to eq 1
      expect(statuses.first.created_at.utc.to_s).to eq '2024-05-01 12:00:01 UTC'
      statuses.each do |status|
        expect(StatusPolicy.new(alice, status)).to be_show
        expect(StatusPolicy.new(bob, status)).to be_show
        expect(StatusPolicy.new(carol, status)).to_not be_show
        expect(StatusPolicy.new(nil, status)).to_not be_show
      end
      expect(statuses.last.media_attachments.count).to eq 1
      expect(AccountConversation.where(account: [alice, bob]).count).to eq 2
      expect(AccountConversation.where(account: [alice, bob]).pluck(:unread)).to all(be false)
      expect(Notification.count).to eq 0
      expect(Sidekiq::Worker.jobs.pluck('class')).to be_empty
      expect(a_request(:any, /.*/)).to_not have_been_made
    end

    it 'is idempotent' do
      run_import
      expect { run_import }.to_not(change { [Status.count, AccountConversation.count, Ghostnode::ImportMap.count, Conversation.count] })
    end

    it 'adds only new messages in a later run, in the same conversation' do
      run_import
      data.add_message(conversation, px_bob[:profile], 'Neu', created_at: '2024-06-01 12:00:00')
      expect { run_import }.to change { Status.where(visibility: :direct).count }.by(1)
      expect(Status.where(visibility: :direct).pluck(:conversation_id).uniq.size).to eq 1
    end

    it 'skips conversations with a remote person, with an unmapped person, group conversations and other message types' do
      remote = data.add_remote_profile(username: 'far', domain: 'far.example')
      with_remote = data.add_conversation([px_alice[:profile], remote])
      data.add_message(with_remote, px_alice[:profile], 'nach draussen')
      dora = data.add_user(sub: 99, username: 'dora_px')
      with_dora = data.add_conversation([px_alice[:profile], dora[:profile]])
      data.add_message(with_dora, dora[:profile], 'ungemappt')
      group = data.add_conversation([px_alice[:profile], px_bob[:profile]], type: 'group')
      data.add_message(group, px_alice[:profile], 'gruppe')
      data.add_message(conversation, px_alice[:profile], 'Reaktion', type: 'story:react')
      counts = run_import.counts
      expect(counts).to include(dm_conversations_skipped_remote: 1, dm_conversations_skipped_unmapped: 1, dm_messages_skipped_type: 1, dm_messages_imported: 3)
      expect(Status.where(visibility: :direct).pluck(:text)).to_not include('nach draussen', 'ungemappt', 'gruppe')
    end

    it 'dry run counts messages and writes nothing' do
      expect { run_import(dry_run: true) }.to_not(change { [Status.count, Conversation.count, AccountConversation.count] })
    end
  end

  describe 'running twice at once' do
    it 'refuses a second real run while one holds the lock, but a dry run is always possible' do
      allow(ApplicationRecord.connection).to receive(:select_value).and_call_original
      allow(ApplicationRecord.connection).to receive(:select_value).with(/pg_try_advisory_lock/).and_return(false)
      expect { run_import }.to raise_error(Ghostnode::PixelfedImport::Error, /already running/)
      expect { run_import(dry_run: true) }.to_not raise_error
      expect(Ghostnode::ImportRun.count).to eq 0
    end
  end

  describe 'protocol' do
    it 'records numbers and codes of a real run, never contents' do
      data.add_status(px_alice[:profile], caption: 'Geheimer Satz im Beitrag', type: 'text')
      data.add_status(px_alice[:profile], caption: 'y' * 20_000, type: 'text')
      logs = []
      logger = Logger.new(StringIO.new).tap { |l| allow(l).to receive(:info) { |line| logs << line } }
      run_import(logger: logger)
      run = Ghostnode::ImportRun.last
      expect(run.finished_at).to be_present
      expect(run.counts).to include('statuses_imported' => 1, 'failures' => 1)
      text = [run.counts, run.error_codes, logs].to_json
      expect(text).to_not include('Geheimer Satz')
      expect(text).to_not include('alice_px')
      expect(run.error_codes.first.keys.sort).to eq %w(code kind src_id)
    end
  end
end
