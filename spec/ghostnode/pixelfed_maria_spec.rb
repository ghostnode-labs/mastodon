# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'
require 'support/pixelfed_fixture'

# GhostNode fork, stage R6a: the real read path (client program, read-only account) against a MariaDB TEST schema (gn_r6a_pixelfed_test) with
# invented rows - and the same import result as with the fake source. Skipped when no local MariaDB is available.
RSpec.describe Ghostnode::PixelfedImport::MariadbSource, :attachment_processing, :ghostnode do
  before(:all) do
    skip 'no local MariaDB' unless PixelfedFixture::Maria.available?
  end

  let(:root) { Dir.mktmpdir('pixelfed-media') }
  let(:data) { PixelfedFixture::Data.new(root) }
  let(:fake) { PixelfedFixture::FixtureSource.new(data) }
  let(:env) { PixelfedFixture::Maria.env('GHOSTNODE_PIXELFED_MEDIA_ROOT' => root) }
  let(:config) { Ghostnode::PixelfedImport::Config.from_env(env) }
  let(:source) { described_class.new(config) }

  let!(:alice_user) { ghostnode_user(sub: '42') }
  let!(:bob_user) { ghostnode_user(sub: '43') }

  before do
    px_alice = data.add_user(sub: 42, username: 'alice_px')
    px_bob = data.add_user(sub: 43, username: 'bob_px', private: true)
    @s1 = data.add_status(px_alice[:profile], caption: "Zeile eins\nZeile \"zwei\" 'drei' \\ \u00e4\u00f6\u00fc \u{1F43E}", cw: 'CW', nsfw: true,
                                              media: [{ path: 'public/m/_v2/1/a/1.jpg', alt: "Alt \"Text\" \\ \u00e4" }])
    data.add_status(px_alice[:profile], caption: 'Zwei', created_at: '2023-12-31 23:59:59', scope: 'private', type: 'text')
    data.add_status(px_alice[:profile], caption: 'Antwort', type: 'reply', reply_to: @s1)
    data.add_collection(px_alice[:profile], items: [@s1])
    data.add_follow(px_alice[:profile], px_bob[:profile])
    remote = data.add_remote_profile(username: 'far', domain: 'far.example')
    data.add_follow(remote, px_bob[:profile])
    conversation = data.add_conversation([px_alice[:profile], px_bob[:profile]])
    data.add_message(conversation, px_alice[:profile], "Hallo\nBob \u00e4", created_at: '2024-05-01 12:00:01')
    data.add_message(conversation, px_bob[:profile], 'Hallo', deleted: true)
    PixelfedFixture::Maria.load(data)
  end

  after do
    PixelfedFixture::Maria.drop
    FileUtils.rm_rf(root)
  end

  it 'answers every question exactly like the fake source (same rows, same meaning)' do
    expect(source.database_name).to eq PixelfedFixture::Maria::DB
    expect(source.logins(0, 10)).to eq fake.logins(0, 10)
    pid = data.rows_for('profiles').first['id']
    expect(source.statuses(pid, 0, 10)).to eq fake.statuses(pid, 0, 10)
    expect(source.statuses(pid, @s1, 10)).to eq fake.statuses(pid, @s1, 10)
    ids = fake.statuses(pid, 0, 10).pluck('id')
    expect(source.media_of(ids)).to eq fake.media_of(ids)
    expect(source.collections(pid)).to eq fake.collections(pid)
    expect(source.collection_items(data.rows_for('collections').first['id'])).to eq fake.collection_items(data.rows_for('collections').first['id'])
    expect(source.local_follows(0, 10)).to eq fake.local_follows(0, 10)
    expect(source.dm_conversations(0, 10)).to eq fake.dm_conversations(0, 10)
    conversation = data.rows_for('dm_conversations').first['id']
    expect(source.dm_messages(conversation, 0, 10)).to eq fake.dm_messages(conversation, 0, 10)
    expect(source.profile_domains(data.rows_for('profiles').pluck('id'))).to eq fake.profile_domains(data.rows_for('profiles').pluck('id'))
  end

  it 'accepts the read-only account and the expected layout' do
    expect(source.check!).to be true
  end

  it 'refuses an account that could write (root) and an account with grant option' do
    writer = described_class.new(Ghostnode::PixelfedImport::Config.new(db_name: PixelfedFixture::Maria::DB, db_user: 'root', media_root: root))
    expect { writer.check! }.to raise_error(Ghostnode::PixelfedImport::SourceError, /more than read rights/)
    PixelfedFixture::Maria.sql("GRANT SELECT ON `#{PixelfedFixture::Maria::DB}`.* TO '#{PixelfedFixture::Maria::USER}'@'localhost' WITH GRANT OPTION;")
    expect { source.check! }.to raise_error(Ghostnode::PixelfedImport::SourceError, /GRANT OPTION/)
  end

  it 'refuses an account with INSERT right' do
    PixelfedFixture::Maria.sql("GRANT INSERT ON `#{PixelfedFixture::Maria::DB}`.* TO '#{PixelfedFixture::Maria::USER}'@'localhost';")
    expect { source.check! }.to raise_error(Ghostnode::PixelfedImport::SourceError, /more than read rights/)
  end

  it 'refuses a schema that is not the expected layout' do
    PixelfedFixture::Maria.sql('ALTER TABLE statuses DROP COLUMN cw_summary;', db: PixelfedFixture::Maria::DB)
    expect { source.check! }.to raise_error(Ghostnode::PixelfedImport::SourceError, /statuses.cw_summary/)
  end

  it 'cannot write even when it tries (read-only account and read-only session)' do
    expect { PixelfedFixture::Maria.sql('SELECT 1') }.to_not raise_error
    out, status = Open3.capture2e({ 'MYSQL_PWD' => PixelfedFixture::Maria::PASSWORD }, 'mariadb', "--user=#{PixelfedFixture::Maria::USER}", '--socket=/run/mysqld/mysqld.sock',
                                  PixelfedFixture::Maria::DB, stdin_data: "DELETE FROM statuses;\n")
    expect(status).to_not be_success
    expect(out).to match(/denied/i)
    expect(PixelfedFixture::Maria.sql('SELECT COUNT(*) FROM statuses', db: PixelfedFixture::Maria::DB).to_i).to eq 3
  end

  it 'never puts the password into the argument list' do
    args = source.send(:client_args)
    expect(args.first).to eq '--no-defaults' # no option file can change the account or add an init command
    expect(args.join(' ')).to_not include(PixelfedFixture::Maria::PASSWORD)
    expect(source.send(:client_env)).to eq('MYSQL_PWD' => PixelfedFixture::Maria::PASSWORD)
  end

  it 'refuses a connection to another database than configured and the 18+ instance names' do
    expect { Ghostnode::PixelfedImport::Config.new(db_name: 'darkroom', db_user: 'ro', media_root: root).validate! }.to raise_error(Ghostnode::PixelfedImport::ConfigError, /18\+/)
    expect { Ghostnode::PixelfedImport::Config.new(db_name: 'pixelfed_strip', db_user: 'ro', media_root: root).validate! }.to raise_error(Ghostnode::PixelfedImport::ConfigError)
    expect { Ghostnode::PixelfedImport::Config.new(db_name: 'x; DROP', db_user: 'ro', media_root: root).validate! }.to raise_error(Ghostnode::PixelfedImport::ConfigError)
  end

  it 'imports the same result as the fake source, through the runner (dry run first, then real, then again)' do
    out = StringIO.new
    expect { Ghostnode::PixelfedImport::Runner.import(mode: :dry_run, env: env, out: out) }.to_not(change { [Status.count, Ghostnode::ImportMap.count] })
    expect(out.string).to include('DRY RUN')
    result = Ghostnode::PixelfedImport::Runner.import(mode: :run, env: env, out: StringIO.new)
    expect(result.counts).to include(statuses_imported: 2, dm_messages_imported: 1, follows_imported: 1, albums_imported: 1, media_imported: 1, accounts_locked: 1)
    expect(bob_user.account.reload.locked).to be true # private Pixelfed profile (read through the real client)
    first = Status.find(Ghostnode::ImportMap.find_by!(kind: 'status', src_id: @s1).target_id)
    expect(first.text).to eq "Zeile eins\nZeile \"zwei\" 'drei' \\ \u00e4\u00f6\u00fc \u{1F43E}"
    expect(first.media_attachments.first.description).to eq 'Alt "Text" \\ ä'
    expect(first).to have_attributes(sensitive: true, spoiler_text: 'CW')
    expect(Status.where(visibility: :direct).pluck(:text)).to eq ["Hallo\nBob ä"]
    expect { Ghostnode::PixelfedImport::Runner.import(mode: :run, env: env, out: StringIO.new) }.to_not(change { [Status.count, MediaAttachment.count, Follow.count, GhostAlbum.count] })
    expect(a_request(:any, /.*/)).to_not have_been_made
  end

  it 'writes the redirect list of old paths (names and numbers only)' do
    Ghostnode::PixelfedImport::Runner.import(mode: :run, env: env, out: StringIO.new)
    file = File.join(root, 'redirects.tsv')
    expect(Ghostnode::PixelfedImport::Runner.redirects(file, out: StringIO.new)).to eq 3
    lines = File.readlines(file, chomp: true).map { |l| l.split("\t") }
    expect(lines.map(&:first)).to include("/p/alice_px/#{@s1}", a_string_matching(%r{\A/c/\d+\z}))
    expect(lines.map(&:last)).to all(start_with("https://#{Rails.configuration.x.local_domain}/"))
    out = StringIO.new
    Ghostnode::PixelfedImport::Runner.status(out: out)
    expect(out.string).to include('status', 'Last run')
  end
end
