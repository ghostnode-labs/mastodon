# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

# GhostNode (stage R5e): posts of other servers get the mark from clear signals and are then gone without the gate.
RSpec.describe 'Ghostnode marked posts of other servers', :ghostnode, type: :request do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  let(:sender) { Fabricate(:account, domain: 'remote.test', protocol: :activitypub, uri: 'https://remote.test/users/a', followers_url: 'https://remote.test/users/a/followers') }
  let(:viewer) { ghostnode_user(sub: '43') }
  let(:token) { Fabricate(:accessible_access_token, resource_owner_id: viewer.id, scopes: 'read write') }
  let(:headers) { { 'Authorization' => "Bearer #{token.token}" } }

  before { stub_gate(open: false) }

  def stub_gate(open:)
    stub_site do |act, body|
      case act
      when 'gate.check'
        ok = body['area'] != 'adult' || open
        { 'ok' => ok, 'reason' => ok ? '' : 'denied', 'ttl' => 0 }
      when 'state.get' then { 'ok' => true, 'maintenance' => false, 'panic' => false, 'adult_off' => false, 'version' => 1 }
      when 'user.get' then { 'ok' => true, 'found' => true, 'active' => true, 'banned' => false, 'deleted' => false, 'username' => 'u', 'roles' => [], 'perms' => [], 'twofa_ok' => true }
      when 'perm.check' then { 'ok' => false }
      else { 'ok' => true, 'id' => 1 }
      end
    end
    Ghostnode::Gate.invalidate_all
  end

  def note(number, extra = {})
    {
      'id' => "https://remote.test/users/a/statuses/#{number}", 'type' => 'Note', 'attributedTo' => sender.uri,
      'content' => "REMOTEMARKER#{number}", 'published' => 1.hour.ago.utc.iso8601, 'to' => 'https://www.w3.org/ns/activitystreams#Public'
    }.merge(extra.stringify_keys)
  end

  def activity(type, object)
    { '@context' => 'https://www.w3.org/ns/activitystreams', 'id' => "#{object['id']}/#{type.downcase}/#{SecureRandom.hex(4)}", 'type' => type, 'actor' => sender.uri, 'object' => object }
  end

  # as a delivery: the inbox worker runs outside a restricted request
  def deliver(type, object)
    ActivityPub::Activity.factory(activity(type, object), sender, delivered_to_account_id: viewer.account_id).perform
    Status.unscoped.find_by(uri: object['id'])
  end

  def hashtag(name)
    { 'type' => 'Hashtag', 'name' => "##{name}" }
  end

  def image
    { 'type' => 'Document', 'mediaType' => 'image/png', 'url' => 'https://remote.test/files/a.png' }
  end

  def stub_image
    stub_request(:get, 'https://remote.test/files/a.png').to_return(status: 200, body: file_fixture('600x400.png').binread, headers: { 'Content-Type' => 'image/png' })
  end

  def public_files(media)
    Dir.glob(Rails.public_path.join('system', 'cache', 'media_attachments', '**', format('%018d', media.id).scan(/\d{3}/).join('/'), '**', '*').to_s).select { |f| File.file?(f) }
  end

  describe 'on arrival' do
    [
      { summary: 'Adult content' },
      { summary: 'Non-sexual nudity; Adult content', sensitive: true },
      { summary: 'NSFW' },
      { summary: 'cw: 18+ only' },
      { summary: 'Porn' },
      { summary: 'Sexually explicit' },
      { summaryMap: { 'de' => 'Pornografie' } },
      { summaryMap: { 'ja' => '成人向けの絵' } },
      { summary: 'Contenu pour adultes' },
      { tag: [{ 'type' => 'Hashtag', 'name' => '#NSFW' }] },
      { tag: { 'type' => 'Hashtag', 'name' => '#hentai' } },
    ].each_with_index do |extra, index|
      it "marks #{extra}" do
        status = deliver('Create', note(index, extra))
        expect([status.adult_mark?, status.sensitive?]).to eq [true, true]
      end
    end

    [
      { sensitive: true },
      { summary: 'Sexually suggestive; Non-sexual nudity', sensitive: true },
      { summary: 'Explicit or potentially disturbing media', sensitive: true },
      { summary: 'Spoiler: film ending', sensitive: true },
      { summary: 'gore, violence', sensitive: true },
      { summary: 'food porn', sensitive: true },
      { summary: 'young adult content (books)' },
      { summary: 'no NSFW here' },
      { summary: 'adulthood and taxes' },
      { summary: 'it is 2018+ and +18 °C' },
      { content: 'a talk about adult content and porn laws' },
      { tag: [{ 'type' => 'Hashtag', 'name' => '#foodporn' }, { 'type' => 'Hashtag', 'name' => '#adulting' }] },
    ].each_with_index do |extra, index|
      it "leaves #{extra} unmarked" do
        expect(deliver('Create', note(100 + index, extra)).adult_mark?).to be false
      end
    end

    it 'marks every post of a server of the separate list' do
      Ghostnode::AdultDomain.create!(domain: 'remote.test')
      expect(Ghostnode::AdultSignals.incoming?(note(1), sender)).to be true
    end

    it 'keeps the files of a marked post out of the public storage' do
      stub_image
      status = deliver('Create', note(1, summary: 'NSFW', attachment: [image]))
      media = status.media_attachments.first

      expect(media.reload.ghostnode_private).to be true
      expect(media.file.path).to start_with(Ghostnode::PrivateMedia.root)
      expect(File.file?(media.file.path)).to be true
      expect(public_files(media)).to be_empty
    end

    it 'leaves the files of a harmless post where they are' do
      stub_image
      media = deliver('Create', note(2, summary: 'Spoiler', sensitive: true, attachment: [image])).media_attachments.first
      expect(media.reload.ghostnode_private).to be false
      expect(public_files(media)).to_not be_empty
    end

    it 'drops the cached file when there is no private storage' do
      stub_image
      allow(Ghostnode::PrivateMedia).to receive(:available?).and_return(false)
      media = deliver('Create', note(3, summary: 'NSFW', attachment: [image])).media_attachments.first.reload
      expect([media.ghostnode_private, media.file_file_name]).to eq [true, nil]
      expect(public_files(media)).to be_empty
    end

    it 'never stores what the hard limit forbids' do
      expect(deliver('Create', note(4, tag: [hashtag('lolicon')]))).to be_nil
      expect(deliver('Create', note(5, summary: 'NSFW loli'))).to be_nil
      stub_gate(open: true)
      expect(deliver('Create', note(6, tag: [hashtag('nsfw'), hashtag('shota')]))).to be_nil
    end

    it 'does not apply the hard limit to harmless uses' do
      expect(deliver('Create', note(7, summary: 'loli dress fashion'))).to be_present
      expect(deliver('Create', note(8, summary: 'NSFW, no loli'))).to be_present
      expect(deliver('Create', note(9, tag: [hashtag('cubs')], summary: 'baseball'))).to be_present
    end
  end

  describe 'on edits' do
    it 'adds the mark with an edit, moves the files and never takes it away again' do
      stub_image
      status = deliver('Create', note(1, attachment: [image]))
      expect(status.adult_mark?).to be false

      deliver('Update', note(1, summary: 'NSFW', attachment: [image], updated: 30.minutes.ago.utc.iso8601))
      expect(status.reload.adult_mark?).to be true
      expect(public_files(status.media_attachments.first)).to be_empty

      deliver('Update', note(1, content: 'clean now', attachment: [image], updated: 10.minutes.ago.utc.iso8601))
      expect([status.reload.adult_mark?, status.sensitive?]).to eq [true, true]
    end

    it 'downloads a file added by the edit straight into the private storage' do
      stub_image
      status = deliver('Create', note(2))
      deliver('Update', note(2, summary: 'NSFW', attachment: [image], updated: 30.minutes.ago.utc.iso8601))
      media = status.reload.media_attachments.first
      expect(media.ghostnode_private).to be true
      expect(File.file?(media.file.path)).to be true
      expect(public_files(media)).to be_empty
    end

    it 'marks also without an edit date and leaves a harmless edit alone' do
      status = deliver('Create', note(3))
      deliver('Update', note(3, summary: 'Spoiler', sensitive: true, updated: 30.minutes.ago.utc.iso8601))
      expect(status.reload.adult_mark?).to be false

      other = deliver('Create', note(4))
      deliver('Update', note(4, tag: [hashtag('nsfw')]))
      expect(other.reload.adult_mark?).to be true
    end

    it 'removes the stored copy when an edit crosses the hard limit' do
      status = deliver('Create', note(5))
      deliver('Update', note(5, tag: [hashtag('shotacon')], updated: 30.minutes.ago.utc.iso8601))
      expect(Status.unscoped.kept.where(id: status.id)).to_not exist
    end
  end

  describe 'boosts and quotes' do
    it 'marks a boost of a marked post' do
      original = deliver('Create', note(1, summary: 'NSFW'))
      boost = Fabricate(:status, reblog: original, account: Fabricate(:account))
      expect(boost.adult_mark?).to be true
    end

    it 'marks boosts and quotes made before the mark arrived' do
      original = deliver('Create', note(2))
      boost = Fabricate(:status, reblog: original, account: Fabricate(:account))
      quoting = Fabricate(:status, account: Fabricate(:account))
      Quote.create!(status: quoting, quoted_status: original, state: :accepted)

      deliver('Update', note(2, summary: 'NSFW', updated: 30.minutes.ago.utc.iso8601))
      expect([boost, quoting].map { |s| Status.unscoped.find(s.id).adult_mark? }).to eq [true, true]
    end

    it 'marks a quoting post when the quote is linked later' do
      original = deliver('Create', note(3, summary: 'NSFW'))
      quoting = Fabricate(:status, account: Fabricate(:account, domain: 'other.test'))
      quote = Quote.create!(status: quoting, state: :pending)
      expect(quoting.reload.adult_mark?).to be false

      quote.update!(quoted_status: original)
      expect(Status.unscoped.find(quoting.id).adult_mark?).to be true
    end
  end

  describe 'reading without and with the gate' do
    let!(:marked) do
      stub_image
      deliver('Create', note(1, summary: 'NSFW', tag: [hashtag('remotetag')], attachment: [image]))
    end

    before do
      deliver('Create', note(2, summary: 'Spoiler', sensitive: true))
      viewer.account.follow!(sender)
    end

    def bodies
      [
        -> { get '/api/v1/timelines/public', headers: headers },
        -> { get '/api/v1/timelines/tag/remotetag', headers: headers },
        -> { get "/api/v1/accounts/#{sender.id}/statuses", headers: headers },
        -> { get "/api/v1/statuses/#{marked.id}", headers: headers },
        -> { get '/api/v1/notifications', headers: headers },
      ].map do |request|
        request.call
        response.body
      end
    end

    it 'hides the post without the gate and keeps the harmless warning' do
      all = bodies
      all.each { |body| expect(body).to_not include('REMOTEMARKER1') }
      expect(all[0]).to include('REMOTEMARKER2')
      get "/media_proxy/#{MediaAttachment.where(status_id: marked.id).pick(:id)}/original", headers: headers
      expect(response).to have_http_status(404)
    end

    it 'shows everything with the gate, the file through the signed address' do
      stub_gate(open: true)
      get "/api/v1/statuses/#{marked.id}", headers: headers
      url = response.parsed_body['media_attachments'].first['url']
      expect(response.body).to include('REMOTEMARKER1')
      expect(url).to include('/gn/m/')

      get URI(url).path
      expect(response).to have_http_status(200)
      expect(response.headers['X-Accel-Redirect']).to include('cache/media_attachments')

      stub_gate(open: false)
      Rails.cache.clear
      get URI(url).path
      expect(response).to have_http_status(404)
    end
  end

  it 'does not show or store a marked post twice when someone without the gate looks it up by address' do
    stored = deliver('Create', note(1, summary: 'NSFW'))
    body = note(1, summary: 'NSFW').merge('@context' => 'https://www.w3.org/ns/activitystreams')
    stub_request(:get, body['id']).to_return(status: 200, body: JSON.generate(body), headers: { 'Content-Type' => 'application/activity+json' })

    get '/api/v2/search', headers: headers, params: { q: body['id'], resolve: true }

    expect(response.body).to_not include('REMOTEMARKER1')
    expect(response).to have_http_status(200)
    expect(Status.unscoped.where(uri: body['id']).pluck(:id)).to eq [stored.id]
  end

  describe 'catching up on stored posts' do
    let(:tag) { Fabricate(:tag, name: 'nsfw') }

    def old_post(**attributes)
      Fabricate(:status, account: sender, uri: "https://remote.test/s/#{SecureRandom.hex(6)}", local: false, **attributes)
    end

    it 'marks in portions, goes on where it stopped and leaves the rest alone' do
      warned = old_post(spoiler_text: 'Adult content')
      harmless = old_post(spoiler_text: 'Spoiler', sensitive: true)
      tagged = old_post
      tagged.tags << tag
      own = Fabricate(:status, spoiler_text: 'NSFW', account: viewer.account)
      Ghostnode::AdultSweep.restart

      expect(Ghostnode::AdultSweep.step(limit: 1)).to eq 1
      expect(Ghostnode::AdultSweep.position).to eq warned.id
      Ghostnode::AdultSweepWorker.new.perform

      expect([warned, harmless, tagged, own].map { |s| Status.unscoped.find(s.id).adult_mark? }).to eq [true, false, true, false]
      expect(Ghostnode::AdultSweep.step).to eq 0
    end

    it 'comes back to a post that could not be handled' do
      warned = old_post(spoiler_text: 'NSFW')
      Ghostnode::AdultSweep.restart
      allow(Ghostnode::AdultMark).to receive(:apply!).and_raise(IOError)
      Ghostnode::AdultSweep.step
      expect(Status.unscoped.find(warned.id).adult_mark?).to be false

      allow(Ghostnode::AdultMark).to receive(:apply!).and_call_original
      Ghostnode::AdultSweep.step
      expect(Status.unscoped.find(warned.id).adult_mark?).to be true
    end

    it 'moves public files of already marked posts' do
      stub_image
      status = deliver('Create', note(7, attachment: [image]))
      media = status.media_attachments.first
      status.update_columns(adult_mark: true)
      expect(public_files(media)).to_not be_empty

      Ghostnode::AdultSweep.restart
      Ghostnode::AdultSweep.step
      expect(public_files(media)).to be_empty
      expect(media.reload.ghostnode_private).to be true
    end

    it 'is scheduled, so it starts by itself after a deploy' do
      schedule = YAML.safe_load(ERB.new(Rails.root.join('config', 'sidekiq.yml').read).result, permitted_classes: [Symbol])
      expect(schedule.dig(:scheduler, :schedule, 'ghostnode_adult_sweep', 'class')).to eq 'Ghostnode::AdultSweepWorker'
    end
  end
end
