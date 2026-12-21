# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'
require 'support/pixelfed_fixture'

# GhostNode fork, stage R6a (security review): visibility never wider than in Pixelfed, private profile locks the account, moderation flags
# of Pixelfed admins, no FASP announcement, archive posts out of Discover, 18+ instance refused by host and real path, media file types.
# Only invented data, a fake source, WebMock (no request may leave).
RSpec.describe Ghostnode::PixelfedImport::Importer, :attachment_processing, :ghostnode do
  let(:root) { Dir.mktmpdir('pixelfed-media') }
  let(:data) { PixelfedFixture::Data.new(root) }
  let(:source) { PixelfedFixture::FixtureSource.new(data) }

  let!(:alice_user) { ghostnode_user(sub: '42') }
  let(:alice) { alice_user.account }
  let!(:bob_user) { ghostnode_user(sub: '43') }
  let(:bob) { bob_user.account }

  after { FileUtils.rm_rf(root) }

  def run_import(**) = described_class.new(source: source, media_root: root, **).run

  def mapped_status(src_id) = Ghostnode::ImportMap.find_by(source: 'pixelfed', kind: 'status', src_id: src_id)&.then { |e| Status.find(e.target_id) }

  def photo(path) = [{ path: path, alt: 'Bild' }]

  describe 'visibility' do
    let!(:px_alice) { data.add_user(sub: 42, username: 'alice_px') }

    it 'never imports archived, draft or unknown posts (they are visible only to the author in Pixelfed)' do
      archived = data.add_status(px_alice[:profile], caption: 'Archiv', scope: 'archived', type: 'text')
      draft = data.add_status(px_alice[:profile], caption: 'Entwurf', scope: 'draft', type: 'text')
      odd = data.add_status(px_alice[:profile], caption: 'Komisch', scope: nil, type: 'text')
      ok = data.add_status(px_alice[:profile], caption: 'Offen', scope: 'public', type: 'text')
      counts = run_import.counts
      expect(counts[:statuses_skipped_visibility]).to eq 3
      expect([archived, draft, odd].map { |id| mapped_status(id) }).to all(be_nil)
      expect(mapped_status(ok).visibility).to eq 'public'
    end

    it 'locks the account of a private Pixelfed profile, never unlocks one, and a dry run changes nothing' do
      data.rows_for('profiles').find { |p| p['id'] == px_alice[:profile] }['is_private'] = 1
      expect(run_import(dry_run: true).counts).to include(accounts_would_lock: 1)
      expect(alice.reload.locked).to be false
      expect(run_import.counts).to include(accounts_locked: 1)
      expect(alice.reload.locked).to be true
      expect(run_import.counts).to_not have_key(:accounts_locked) # already locked: nothing to do
      expect(Sidekiq::Worker.jobs.pluck('class')).to_not include('ActivityPub::UpdateDistributionWorker')
    end

    it 'never unlocks a locked account when the Pixelfed profile is public' do
      alice.update!(locked: true)
      data.add_status(px_alice[:profile], caption: 'Offen', type: 'text')
      run_import
      expect(alice.reload.locked).to be true
    end

    it 'keeps albums of a private profile private (title and description only for followers)' do
      data.rows_for('profiles').find { |p| p['id'] == px_alice[:profile] }['is_private'] = 1
      s1 = data.add_status(px_alice[:profile], caption: 'Eins', media: photo('public/m/1.jpg'))
      data.add_collection(px_alice[:profile], title: 'Urlaub', visibility: 'public', items: [s1])
      run_import
      album = GhostAlbum.find_by!(account: alice)
      expect(album.visibility).to eq 'private'
      expect(album.visible_to?(nil)).to be false
      expect(album.federable_statuses).to be_empty
    end

    it 'shortens an over-long collection title instead of failing' do
      data.add_collection(px_alice[:profile], title: 'T' * 500, description: 'D' * 5000, items: [])
      run_import
      album = GhostAlbum.find_by!(account: alice)
      expect(album.title.size).to eq GhostAlbum::TITLE_MAX
      expect(album.description.size).to eq GhostAlbum::DESCRIPTION_MAX
    end

    it 'respects the moderation flags of a Pixelfed admin: "unlisted" keeps public posts unlisted, "cw" makes every post sensitive' do
      profile = data.rows_for('profiles').find { |p| p['id'] == px_alice[:profile] }
      profile['unlisted'] = 1
      profile['cw'] = 1
      open_post = data.add_status(px_alice[:profile], caption: 'Offen', type: 'text')
      private_post = data.add_status(px_alice[:profile], caption: 'Privat', scope: 'private', type: 'text')
      run_import
      expect(mapped_status(open_post)).to have_attributes(visibility: 'unlisted', sensitive: true)
      expect(mapped_status(private_post)).to have_attributes(visibility: 'private', sensitive: true)
    end

    it 'removes NUL characters that PostgreSQL cannot store instead of losing the post' do
      post = data.add_status(px_alice[:profile], caption: "A\u0000B", type: 'text')
      run_import
      expect(mapped_status(post).text).to eq 'AB'
    end
  end

  describe 'accounts' do
    let!(:px_alice) { data.add_user(sub: 42, username: 'alice_px') }

    before { data.add_status(px_alice[:profile], caption: 'Hallo', type: 'text') }

    it 'does not import into an account that moved away, is not approved or is a memorial' do
      alice.update!(moved_to_account: Fabricate(:account))
      expect(run_import.counts).to include(profiles_unavailable: 1)
      alice.update!(moved_to_account: nil)
      alice_user.update!(approved: false)
      expect(run_import.counts).to include(profiles_unavailable: 1)
      alice_user.update!(approved: true)
      alice.update!(memorial: true)
      expect(run_import.counts).to include(profiles_unavailable: 1)
      expect(Status.where(account: alice)).to be_empty
    end

    [' 42', '42 ', '042', '42abc', "42\n", ''].each do |bad|
      it "never maps a GhostID that is not exactly a website id (#{bad.inspect})" do
        data.rows_for('user_oidc_mappings').first['oidc_id'] = bad
        counts = run_import.counts
        expect(counts[:profiles_mapped].to_i).to eq 0
        expect(Status.count).to eq 0
      end
    end
  end

  describe 'nothing leaves the server' do
    let!(:px_alice) { data.add_user(sub: 42, username: 'alice_px') }

    it 'announces nothing to FASP providers even when FASP is on and the account is indexable', feature: :fasp do
      alice.update!(indexable: true, discoverable: true)
      data.add_status(px_alice[:profile], caption: 'Offen', type: 'text')
      Sidekiq::Worker.clear_all
      run_import
      expect(Sidekiq::Worker.jobs.pluck('class')).to_not include('Fasp::AnnounceContentLifecycleEventWorker', 'Fasp::AnnounceTrendWorker')
      expect(a_request(:any, /.*/)).to_not have_been_made
    end
  end

  describe 'Discover grid (lead decision: archive posts stay out, profile and albums show them)' do
    let!(:px_alice) { data.add_user(sub: 42, username: 'alice_px') }

    before do
      Setting.local_live_feed_access = 'public'
      alice.update!(discoverable: true)
    end

    it 'shows a normal photo post but never an imported archive post' do
      archived = data.add_status(px_alice[:profile], caption: 'Alt', media: photo('public/m/1.jpg'))
      data.add_collection(px_alice[:profile], visibility: 'public', items: [archived])
      run_import
      archive = mapped_status(archived)
      fresh = PostStatusService.new.call(alice, text: 'Neu', media_ids: [Fabricate(:media_attachment, account: alice).id])
      grid = Ghostnode::PhotoFeed.new(nil).get(20).map(&:id)
      expect(grid).to include(fresh.id)
      expect(grid).to_not include(archive.id)
      expect(AccountStatusesFilter.new(alice, nil).results.pluck(:id)).to include(archive.id)
      expect(GhostAlbum.find_by!(account: alice).statuses_for(nil).map(&:id)).to eq [archive.id]
      expect(Ghostnode::Photos.discover_scope.to_sql).to include('NOT EXISTS (SELECT 1 FROM ghost_import_map')
    end
  end

  describe 'direct messages' do
    let!(:px_alice) { data.add_user(sub: 42, username: 'alice_px') }
    let!(:px_bob) { data.add_user(sub: 43, username: 'bob_px') }

    it 'skips a conversation when one side blocked the other' do
      conversation = data.add_conversation([px_alice[:profile], px_bob[:profile]])
      data.add_message(conversation, px_alice[:profile], 'Hallo')
      bob.block!(alice)
      expect(run_import.counts).to include(dm_conversations_skipped_blocked: 1)
      expect(Status.where(visibility: :direct)).to be_empty
    end

    it 'creates no notification, mail or push and puts the messages only into the conversations of the two people' do
      carol = Fabricate(:user).account
      conversation = data.add_conversation([px_alice[:profile], px_bob[:profile]])
      data.add_message(conversation, px_alice[:profile], 'Hallo Bob', created_at: '2024-05-01 12:00:01')
      data.add_message(conversation, px_bob[:profile], 'Hallo Alice', created_at: '2024-05-01 12:05:00')
      emails = ActionMailer::Base.deliveries.size
      Sidekiq::Worker.clear_all
      run_import
      expect(ActionMailer::Base.deliveries.size).to eq emails
      expect(Notification.count).to eq 0
      expect(Sidekiq::Worker.jobs.pluck('class')).to_not include('Web::PushNotificationWorker', 'LocalNotificationWorker', 'ActionMailer::MailDeliveryJob')
      statuses = Status.where(visibility: :direct).reorder(:id).to_a
      expect(AccountConversation.where(account: carol)).to be_empty
      expect(AccountConversation.find_by!(account: alice).status_ids).to eq statuses.map(&:id)
      expect(AccountConversation.find_by!(account: bob).status_ids).to eq statuses.map(&:id)
      expect(AccountStatusesFilter.new(alice, carol).results.where(id: statuses.map(&:id))).to be_empty
      expect(AccountStatusesFilter.new(alice, nil).results.where(id: statuses.map(&:id))).to be_empty
    end
  end

  describe 'media files' do
    let!(:px_alice) { data.add_user(sub: 42, username: 'alice_px') }

    it 'refuses a FIFO, an empty file and a file over the size limit, without hanging' do
      FileUtils.mkdir_p(File.join(root, 'public/m'))
      File.mkfifo(File.join(root, 'public/m/fifo.jpg'))
      File.write(File.join(root, 'public/m/empty.jpg'), '')
      data.write_picture('public/m/big.jpg', :jpeg)
      stub_const("#{described_class}::MAX_MEDIA_BYTES", 10)
      %w(public/m/fifo.jpg public/m/empty.jpg public/m/big.jpg /dev/zero public/m).each do |bad|
        data.add_status(px_alice[:profile], caption: "bad #{bad}", media: [{ path: bad, write: false }])
      end
      counts = Timeout.timeout(30) { run_import.counts }
      expect(counts[:media_missing]).to eq 5
      expect(Status.count).to eq 0
    end

    it 'refuses a picture that is not one (wrong type behind a .jpg name) without leaving a post or a file' do
      data.add_status(px_alice[:profile], caption: 'Kein Bild', media: [{ path: 'public/m/x.jpg', kind: :'#!/bin/sh echo nope' }])
      counts = run_import.counts
      expect(counts[:failures]).to eq 1
      expect(Status.count).to eq 0
      expect(MediaAttachment.count).to eq 0
    end

    it 'refuses a media root that is a symlink to the 18+ media' do
      dark = Dir.mktmpdir('darkroom')
      link = File.join(Dir.mktmpdir('media'), 'pictures')
      FileUtils.ln_s(dark, link)
      expect { Ghostnode::PixelfedImport::Config.new(db_name: 'pixelfed', db_user: 'ro', media_root: link).validate! }.to raise_error(Ghostnode::PixelfedImport::ConfigError, /18\+/)
    ensure
      FileUtils.rm_rf(dark)
    end
  end

  describe 'configuration of the 18+ instance' do
    let(:ok) { { db_name: 'pixelfed', db_user: 'ro', media_root: root } }

    it 'refuses the darkroom host, database host and socket' do
      config = Ghostnode::PixelfedImport::Config
      expect { config.new(**ok, host: 'darkroom.example').validate! }.to raise_error(Ghostnode::PixelfedImport::ConfigError, /18\+/)
      expect { config.new(**ok, db_host: 'darkroom-db.internal').validate! }.to raise_error(Ghostnode::PixelfedImport::ConfigError, /18\+/)
      expect { config.new(**ok, db_socket: '/run/darkroom/mysqld.sock').validate! }.to raise_error(Ghostnode::PixelfedImport::ConfigError, /18\+/)
      expect { config.new(**ok, db_bin: '/bin/sh').validate! }.to raise_error(Ghostnode::PixelfedImport::ConfigError, /client/)
      expect { config.new(**ok, db_bin: 'sh').validate! }.to raise_error(Ghostnode::PixelfedImport::ConfigError, /client/)
      expect(config.new(**ok, host: 'pixel.example', db_bin: 'mariadb').validate!).to be_a(config)
    end

    it 'never accepts an alias of the 18+ host, even when it is configured' do
      expect(Ghostnode::PixelfedImport::Alias.host('GHOSTNODE_PIXELFED_HOST' => 'darkroom.example')).to be_nil
      expect(Ghostnode::PixelfedImport::Alias.actor?('https://darkroom.example/users/alice', 'GHOSTNODE_PIXELFED_HOST' => 'darkroom.example')).to be false
    end
  end
end
