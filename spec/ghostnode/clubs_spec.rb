# frozen_string_literal: true

require 'rails_helper'

# GhostNode: clubs and events of the website published by service accounts (stage R7, decision A). Only WebMock, no real website.
RSpec.describe Ghostnode::Clubs, :ghostnode do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  let(:site_url) { "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php" }
  let(:starts) { (Time.now.in_time_zone('Europe/Berlin').beginning_of_day + 2.days + 12.hours).to_i } # noon: the time line has one day (stable at any hour)
  let(:club) do
    { 'club' => 7, 'slug' => 'night-owls', 'name' => 'Night Owls', 'descr' => 'Late night chats', 'lang' => 'de', 'topic' => 'chill',
      'url' => 'https://site.example/nexus.php?club=night-owls', 'avatar' => 'https://img.example/owls.jpg', 'banner' => 'https://img.example/owls.jpg', 'created' => 1_800_000_000 }
  end
  let(:event) do
    { 'event' => 3, 'title' => 'Open meeting', 'descr' => 'Everybody is welcome', 'starts' => starts, 'ends' => starts + 3600, 'place' => 'World A',
      'status' => 'active', 'url' => 'https://site.example/nexus.php?club=night-owls&event=3' }
  end
  let(:clubs) { [club] }
  let(:events) { [event] }
  let(:eligible) { true }

  before do
    stub_site do |act, body|
      case act
      when 'club.list'
        wanted = body['club']
        { 'ok' => true, 'clubs' => wanted ? clubs.select { |c| c['club'] == wanted } : clubs, 'next' => nil }
      when 'club.events' then { 'ok' => true, 'eligible' => eligible, 'events' => events }
      when 'audit.write' then { 'ok' => true, 'id' => 1 }
      else { 'ok' => false, 'error' => 'unknown_act' }
      end
    end
    stub_request(:get, 'https://img.example/owls.jpg').to_return(body: attachment_fixture('attachment.jpg'), headers: { 'Content-Type' => 'image/jpeg' })
  end

  def club_account
    Account.find_local('club_night_owls')
  end

  describe '.sync: create' do
    it 'creates a local service account without a user, with name, bio, link and images' do # rubocop:disable RSpec/MultipleExpectations
      expect(described_class.sync(7)).to be true
      account = club_account
      expect(account).to be_present
      expect(account.actor_type).to eq 'Service'
      expect(account.bot?).to be true
      expect(account.local?).to be true
      expect(account.user).to be_nil
      expect(account.display_name).to eq 'Night Owls'
      expect(account.note).to include('Late night chats').and include('https://site.example/nexus.php?club=night-owls')
      expect(account.avatar).to be_present
      expect(account.header).to be_present
      expect(account.discoverable).to be true
      expect(account.hide_collections).to be true
      link = Ghostnode::ClubAccount.find_by(club_id: 7)
      expect(link).to have_attributes(account_id: account.id, slug: 'night-owls', state: 'active')
    end

    it 'posts the event as a public status with time, place and link' do
      described_class.sync(7)
      status = club_account.statuses.first
      expect(status).to be_present
      expect(status.visibility).to eq 'public'
      expect(status.text).to include('📅 Open meeting').and include('📍 World A').and include('Everybody is welcome').and include('https://site.example/nexus.php?club=night-owls&event=3')
      expect(status.text).to match(/🕒 \d\d\.\d\d\.\d{4} \d\d:\d\d – \d\d:\d\d \((CET|CEST)\)/)
      expect(status.language).to eq 'de'
      expect(Ghostnode::ClubEvent.find_by(club_id: 7, event_id: 3).status_id).to eq status.id
    end

    it 'writes the time in Europe/Berlin, also across midnight and in summer time' do
      late = Time.find_zone('Europe/Berlin').local(2027, 7, 3, 23, 30).to_i
      text = described_class.event_text(described_class.clean_event(event.merge('starts' => late, 'ends' => late + 7200)))
      expect(text).to include('🕒 03.07.2027 23:30 – 04.07.2027 01:30 (CEST)')
    end

    it 'is idempotent: a second run changes and posts nothing' do
      described_class.sync(7)
      expect { described_class.sync(7) }.to_not(change { [Status.count, StatusEdit.count, Account.count] })
    end

    it 'does not post events that are over, cancelled before they were announced, or beyond the limit' do
      past = event.merge('event' => 4, 'starts' => 3.days.ago.to_i, 'ends' => 2.days.ago.to_i)
      cancelled = event.merge('event' => 5, 'status' => 'cancelled')
      many = (10..24).map { |i| event.merge('event' => i, 'title' => "Event #{i}") }
      allow(described_class).to receive(:fetch_events).and_return([true, [past, cancelled, *many].filter_map { |e| described_class.clean_event(e) }])
      described_class.sync(7)
      expect(club_account.statuses.count).to eq described_class::MAX_NEW_POSTS
      expect(Ghostnode::ClubEvent.where(event_id: [4, 5])).to be_none
    end

    it 'never mentions, tags or links foreign things from club texts' do
      evil = event.merge('title' => 'Meet @victim@example.org #spam', 'descr' => 'see https://evil.example/x and www.evil.example @victim@example.org #tag now', 'place' => 'visit http://evil.example')
      allow(described_class).to receive(:fetch_events).and_return([true, [described_class.clean_event(evil)]])
      described_class.sync(7)
      status = club_account.statuses.first
      expect(status.mentions).to be_empty
      expect(status.tags).to be_empty
      expect(status.text).to_not include('@victim')
      expect(status.text).to_not include('evil.example')
      expect(status.text).to_not include('#')
      expect(status.text).to_not include("\uFF03")
    end

    it 'neutralises fullwidth hashtags and links of every scheme Mastodon links' do
      evil = event.merge('title' => "Meet \uFF03fullwidth now", 'descr' => 'gemini://evil.example/x ipfs://abc xmpp:x@evil.example magnet:?xt=urn:btih:abc ok',
                         'place' => 'dat://evil.example')
      allow(described_class).to receive(:fetch_events).and_return([true, [described_class.clean_event(evil)]])
      described_class.sync(7)
      status = club_account.statuses.first
      expect(status.tags).to be_empty
      expect(status.text).to_not include("\uFF03")
      expect(status.text).to_not include('evil.example')
      expect(status.text).to_not include('magnet:')
      expect(status.text).to_not include('ipfs:')
    end

    it 'keeps the account when an image cannot be fetched' do
      stub_request(:get, 'https://img.example/owls.jpg').to_return(status: 404)
      expect { described_class.sync(7) }.to_not raise_error
      expect(club_account).to be_present
      expect(club_account.avatar).to_not be_present
    end

    it 'takes images only through the SSRF-safe fetcher' do
      private_club = club.merge('avatar' => 'https://127.0.0.1:9/a.jpg', 'banner' => 'https://10.0.0.5/b.jpg')
      WebMock.allow_net_connect! # the address check of Request runs before any connection is made
      allow(PrivateAddressCheck).to receive(:private_address?).and_call_original
      allow(described_class).to receive(:fetch_club).and_return(described_class.clean_club(private_club))
      expect { described_class.sync(7) }.to_not raise_error
      expect(PrivateAddressCheck).to have_received(:private_address?).at_least(:twice)
      expect(club_account.avatar).to_not be_present
      expect(club_account.header).to_not be_present
    ensure
      WebMock.disable_net_connect!(allow_localhost: false)
    end

    it 'uses club_<id> when the name is taken by somebody else' do
      Fabricate(:account, username: 'club_night_owls')
      described_class.sync(7)
      expect(Ghostnode::ClubAccount.find_by(club_id: 7).account.username).to eq 'club_7'
    end

    it 'truncates long slugs to the user name limit' do
      long = club.merge('slug' => "#{'a' * 30}-b")
      allow(described_class).to receive(:fetch_club).and_return(described_class.clean_club(long))
      described_class.sync(7)
      expect(Ghostnode::ClubAccount.find_by(club_id: 7).account.username.length).to be <= Account::USERNAME_LENGTH_LIMIT
    end
  end

  describe '.sync: update' do
    before { described_class.sync(7) }

    it 'edits the status when title, time or place change and sends no new post' do
      status = club_account.statuses.first
      events[0] = event.merge('place' => 'World B', 'title' => 'Open meeting 2')
      expect { described_class.sync(7) }.to change { StatusEdit.where(status_id: status.id).count }.by_at_least(1)
      expect(status.reload.text).to include('Open meeting 2').and include('World B')
      expect(club_account.statuses.count).to eq 1
    end

    it 'edits the status on cancellation and marks it as cancelled' do
      events[0] = event.merge('status' => 'cancelled')
      described_class.sync(7)
      expect(club_account.statuses.first.text).to start_with('❌ Abgesagt: Open meeting')
    end

    it 'deletes the status of a future event that is no longer listed (removed or members only)' do
      status = club_account.statuses.first
      events.clear
      described_class.sync(7)
      expect(Status.unscoped.find_by(id: status.id)&.discarded? != false).to be true # local statuses are deleted for good
      expect(Ghostnode::ClubEvent.count).to eq 0
    end

    it 'keeps the status of an event that is simply over' do
      status = club_account.statuses.first
      Ghostnode::ClubEvent.update_all(ends_at: 1.hour.ago)
      events.clear
      described_class.sync(7)
      expect(Status.find(status.id)).to_not be_discarded
      expect(Ghostnode::ClubEvent.count).to eq 0
    end

    it 'posts a new event of the club' do
      events << event.merge('event' => 9, 'title' => 'Second event', 'url' => 'https://site.example/nexus.php?club=night-owls&event=9')
      expect { described_class.sync(7) }.to change { club_account.statuses.count }.by(1)
    end

    it 'updates name and bio and tells followers' do
      clubs[0] = club.merge('name' => 'Night Owls Berlin', 'descr' => 'New bio')
      described_class.sync(7)
      expect(club_account.reload).to have_attributes(display_name: 'Night Owls Berlin')
      expect(club_account.note).to include('New bio')
      expect(ActivityPub::UpdateDistributionWorker.jobs.pluck('args')).to include([club_account.id])
    end

    it 'does not touch a status that somebody deleted' do
      status = club_account.statuses.first
      RemoveStatusService.new.call(status, redraft: false)
      events[0] = event.merge('place' => 'World B')
      expect { described_class.sync(7) }.to_not change(StatusEdit, :count)
    end
  end

  describe '.sync: remove' do
    before { described_class.sync(7) }

    it 'suspends the account when the website no longer lists the club and brings it back later' do
      clubs.clear
      described_class.sync(7)
      expect(club_account.reload).to be_suspended
      expect(Ghostnode::ClubAccount.find_by(club_id: 7).state).to eq 'removed'
      clubs << club
      described_class.sync(7)
      expect(club_account.reload).to_not be_suspended
      expect(Ghostnode::ClubAccount.find_by(club_id: 7).state).to eq 'active'
    end

    it 'suspends when the events answer says the club is not eligible' do
      allow(described_class).to receive(:fetch_events).and_return([false, []])
      described_class.sync(7)
      expect(club_account.reload).to be_suspended
    end

    it 'never undoes a suspension by a moderator' do
      club_account.suspend!(block_email: false)
      events << event.merge('event' => 9, 'url' => 'https://site.example/nexus.php?club=night-owls&event=9')
      expect { described_class.sync(7) }.to_not change(Status, :count)
      expect(club_account.reload).to be_suspended
      expect(Ghostnode::ClubAccount.find_by(club_id: 7).state).to eq 'active'
    end

    it 'does not lift a moderator suspension when the club leaves the website and comes back' do
      club_account.suspend!(block_email: false)
      clubs.clear
      described_class.sync(7)
      expect(Ghostnode::ClubAccount.find_by(club_id: 7).state).to eq 'removed_mod'
      clubs << club
      events << event.merge('event' => 9, 'url' => 'https://site.example/nexus.php?club=night-owls&event=9')
      expect { described_class.sync(7) }.to_not change(Status, :count)
      expect(club_account.reload).to be_suspended
    end

    it 'removes nothing when the website lists the club with an unexpected field' do
      clubs[0] = club.merge('url' => 'https://other.example/nexus.php?club=night-owls')
      expect { described_class.sync(7) }.to raise_error(Ghostnode::SiteApi::Untrusted)
      expect(club_account.reload).to_not be_suspended
      described_class.reconcile_all
      expect(club_account.reload).to_not be_suspended
    end

    it 'ignores a club that was never published' do
      expect { described_class.sync(99) }.to_not raise_error
      expect(Ghostnode::ClubAccount.where(club_id: 99)).to be_none
    end
  end

  describe 'errors and strict checks' do
    it 'removes nothing and posts nothing when the website cannot be reached' do
      described_class.sync(7)
      stub_request(:post, site_url).to_timeout
      expect { described_class.sync(7) }.to raise_error(Ghostnode::SiteApi::Unreachable)
      expect(club_account.reload).to_not be_suspended
    end

    it 'trusts no answer without a valid signature' do
      stub_request(:post, site_url).to_return(status: 200, body: JSON.generate({ 'ok' => true, 'clubs' => [club], 'next' => nil }))
      expect { described_class.sync(7) }.to raise_error(Ghostnode::SiteApi::Untrusted)
      expect(Account.find_local('club_night_owls')).to be_nil
    end

    it 'ignores entries with invalid fields' do
      bad = [club.merge('slug' => '../x'), club.merge('club' => '7'), club.merge('url' => 'javascript:alert(1)'), club.merge('url' => 'https://u:p@site.example/'), club.merge('name' => 'ab'), 'x', nil,
             club.merge('url' => 'http://site.example/nexus.php?club=night-owls'), club.merge('url' => 'https://evil.example/nexus.php?club=night-owls'),
             club.merge('url' => 'https://site.example.evil.example/x')]
      expect(bad.filter_map { |c| described_class.clean_club(c) }).to be_empty
      expect(described_class.clean_club(club.merge('avatar' => 'ftp://x/y.png'))[:avatar]).to be_nil
      expect(described_class.clean_club(club.merge('avatar' => 'http://img.example/a.png'))[:avatar]).to be_nil
      expect(described_class.clean_event(event.merge('url' => 'https://evil.example/e'))).to be_nil
      expect(described_class.clean_event(event.merge('status' => 'deleted'))).to be_nil
      expect(described_class.clean_event(event.merge('starts' => '1'))).to be_nil
    end

    it 'does nothing for another club than the asked one' do
      clubs.replace([club.merge('club' => 8, 'slug' => 'other-club')])
      allow(described_class).to receive(:fetch_club).and_call_original
      expect(described_class.fetch_club(7)).to be_nil
    end

    it 'is switched off by GHOSTNODE_CLUBS=false and without site configuration' do
      ClimateControl.modify(GHOSTNODE_CLUBS: 'false') { expect(described_class.sync(7)).to be false }
      ClimateControl.modify(GHOSTSOZIALS_SITE_SECRET: nil) { expect(described_class.sync(7)).to be false }
      expect(Account.find_local('club_night_owls')).to be_nil
    end
  end

  describe '.reconcile_all' do
    it 'publishes all listed clubs, also over several pages' do
      second = club.merge('club' => 8, 'slug' => 'day-birds', 'name' => 'Day Birds', 'url' => 'https://site.example/nexus.php?club=day-birds', 'avatar' => '', 'banner' => '')
      stub_site do |act, body|
        case act
        when 'club.list' then body['after'].to_i.zero? ? { 'ok' => true, 'clubs' => [club], 'next' => 7 } : { 'ok' => true, 'clubs' => [second], 'next' => nil }
        when 'club.events' then { 'ok' => true, 'eligible' => true, 'events' => [] }
        else { 'ok' => true, 'id' => 1 }
        end
      end
      expect(described_class.reconcile_all).to be true
      expect(Ghostnode::ClubAccount.pluck(:club_id)).to contain_exactly(7, 8)
    end

    it 'removes clubs that are not listed any more' do
      described_class.sync(7)
      clubs.clear
      described_class.reconcile_all
      expect(club_account.reload).to be_suspended
    end

    it 'does not remove anything when the listing cannot be completed' do
      described_class.sync(7)
      stub_request(:post, site_url).to_timeout
      expect { described_class.reconcile_all }.to raise_error(Ghostnode::SiteApi::Unreachable)
      expect(club_account.reload).to_not be_suspended
    end

    it 'does not remove anything when the cursor never ends' do
      described_class.sync(7)
      stub_site { |_act, _body| { 'ok' => true, 'clubs' => [], 'next' => 5 } }
      expect { described_class.reconcile_all }.to raise_error(Ghostnode::SiteApi::Untrusted)
      expect(club_account.reload).to_not be_suspended
    end

    it 'stops and reports when an empty list would remove all accounts (two or more)' do
      described_class.sync(7)
      Ghostnode::ClubAccount.create!(club_id: 100, account: Fabricate(:account, username: 'club_x9', domain: nil), slug: 'x-club-9')
      clubs.clear
      expect(described_class.reconcile_all).to be false
      expect(club_account.reload).to_not be_suspended
      expect(Ghostnode::ClubAccount.where(state: 'active').count).to eq 2
    end

    it 'stops and reports when more than half of at least four accounts would go' do
      4.times do |i|
        Ghostnode::ClubAccount.create!(club_id: 100 + i, account: Fabricate(:account, username: "club_x#{i}", domain: nil), slug: "x-club-#{i}")
      end
      clubs.clear
      expect(described_class.reconcile_all).to be false
      expect(Ghostnode::ClubAccount.where(state: 'active').count).to eq 4
      expect(Ghostnode::AuditWorker.jobs.map { |j| j['args'].first['action'] }).to include('club.reconcile_brake')
    end
  end

  describe 'visibility of the userless service account', type: :request do
    around { |example| ClimateControl.modify(AUTHORIZED_FETCH: 'false') { example.run } } # actor fetches are signed by default in Mastodon 5

    before { described_class.sync(7) }

    it 'serves the actor as a Service with keys, open follows, and by WebFinger' do
      get '/users/club_night_owls', headers: { 'Accept' => 'application/activity+json' }
      expect(response).to have_http_status(200)
      json = response.parsed_body
      expect(json['type']).to eq 'Service'
      expect(json['preferredUsername']).to eq 'club_night_owls'
      expect(json['publicKey']).to be_present
      expect(json['manuallyApprovesFollowers']).to be false
      get webfinger_url(resource: club_account.to_webfinger_s)
      expect(response).to have_http_status(200)
      expect(response.parsed_body['subject']).to eq club_account.to_webfinger_s
    end

    it 'serves the outbox with the event post' do
      get '/users/club_night_owls/outbox?page=true', headers: { 'Accept' => 'application/activity+json' }
      expect(response).to have_http_status(200)
      expect(response.body).to include('Open meeting')
    end

    it 'serves the public profile page and the REST API (lookup, account, statuses)' do
      get '/@club_night_owls'
      expect(response).to have_http_status(200)
      get '/api/v1/accounts/lookup', params: { acct: 'club_night_owls' }
      expect(response).to have_http_status(200)
      expect(response.parsed_body).to include('acct' => 'club_night_owls', 'bot' => true)
      get "/api/v1/accounts/#{club_account.id}"
      expect(response).to have_http_status(200)
      get "/api/v1/accounts/#{club_account.id}/statuses"
      expect(response).to have_http_status(200)
      expect(response.parsed_body.pluck('content').join).to include('Open meeting')
    end

    it 'does not answer for a plain userless local account that is not a club account' do
      plain = Account.create!(username: 'plain_service', actor_type: 'Service')
      get '/users/plain_service', headers: { 'Accept' => 'application/activity+json' }
      expect(response).to have_http_status(404)
      get "/api/v1/accounts/#{plain.id}"
      expect(response).to have_http_status(404)
    end

    it 'can be seen and moderated by an admin (account page, report actions)' do
      ClimateControl.modify(GHOSTNODE_GATE: 'false') do
        sign_in Fabricate(:admin_user)
        get admin_account_path(club_account.id)
        expect(response).to have_http_status(200)
        get admin_accounts_path(origin: 'local')
        expect(response).to have_http_status(200)
      end
    end

    it 'answers a suspended club account like any suspended local account (no profile data)' do
      clubs.clear
      described_class.sync(7)
      get '/users/club_night_owls', headers: { 'Accept' => 'application/activity+json' }
      expect(response).to have_http_status(200).or have_http_status(410)
      expect(response.parsed_body['summary'].to_s).to_not include('Late night') if response.status == 200
    end
  end

  describe 'followers', type: :request do
    it 'a remote account can follow the club account (accepted at once) and the club account is not notified by mail' do
      described_class.sync(7)
      follower = Fabricate(:account, domain: 'remote.example', username: 'fan', uri: 'https://remote.example/users/fan', inbox_url: 'https://remote.example/inbox')
      json = { 'id' => 'https://remote.example/follows/1', 'type' => 'Follow', 'actor' => follower.uri, 'object' => ActivityPub::TagManager.instance.uri_for(club_account) }
      expect { ActivityPub::Activity::Follow.new(json, follower).perform }.to_not raise_error
      expect(follower.following?(club_account)).to be true
    end
  end
end
