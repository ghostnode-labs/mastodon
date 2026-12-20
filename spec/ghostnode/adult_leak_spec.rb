# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

# GhostNode (stage R5b): leak tests for marked posts. WebMock only (a fake website), no real server or account.
# A marked post (statuses.adult_mark) must show up NOWHERE for a person without the gate, a logged-out person, while the website is
# unreachable and while panic is on - and it must show up with an open gate. The wording of the post is a marker string.
RSpec.describe 'Ghostnode marked posts: reading', :ghostnode, type: :request do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  let(:site_url) { "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php" }
  let(:author) { ghostnode_user(sub: '42') }
  let(:viewer) { ghostnode_user(sub: '43') }
  let(:marker) { 'MARKEDMARKERTEXT' }
  let!(:open_post) { Fabricate(:status, account: author.account, text: 'plain visible post', visibility: :public) }
  let!(:marked_post) { mark(Fabricate(:status, account: author.account, text: "#{marker} #leaktag", visibility: :public)) }
  let(:viewer_token) { Fabricate(:accessible_access_token, resource_owner_id: viewer.id, scopes: 'read write follow') }
  let(:viewer_headers) { { 'Authorization' => "Bearer #{viewer_token.token}" } }
  let(:account_name) { author.account.username }

  # no gate in the specs for creating fixtures: set the column directly
  def mark(status)
    status.update_columns(adult_mark: true, sensitive: true)
    status.tap(&:reload)
  end

  # the website: adult gate open only for the given GhostID numbers; panic = state says panic and 18+ off
  def stub_viewer_site(adult_subs: [], panic: false)
    stub_site do |act, body|
      case act
      when 'gate.check'
        if body['area'] == 'adult'
          ok = adult_subs.include?(body['sub'])
          { 'ok' => ok, 'reason' => ok ? '' : 'denied', 'ttl' => 0 }
        else
          { 'ok' => true, 'reason' => '', 'ttl' => 15 }
        end
      when 'state.get' then { 'ok' => true, 'maintenance' => false, 'panic' => panic, 'adult_off' => panic, 'version' => 1 }
      when 'user.get' then { 'ok' => true, 'found' => true, 'active' => true, 'banned' => false, 'deleted' => false, 'username' => 'u', 'roles' => [], 'perms' => [], 'twofa_ok' => true }
      when 'perm.check' then { 'ok' => false }
      when 'audit.write' then { 'ok' => true, 'id' => 1 }
      else { 'ok' => false, 'error' => 'unknown_act' }
      end
    end
    Ghostnode::Gate.invalidate_all
  end

  def sign_in_with_ghostid(user)
    allow(Ghostnode::Gate).to receive(:login_method_for).and_return('oidc')
    sign_in user
  end

  def expect_no_mark(body, name = 'response')
    expect(body).to_not(include(marker), "#{name} leaked the text: #{body[0, 300]}")
    expect(body).to_not(include(marked_post.id.to_s), "#{name} leaked the id: #{body[0, 300]}")
  end

  # every way of asking that lists, finds or resolves posts; each returns the response body
  def api_reads(headers)
    FeedManager.instance.tap { |fm| redis.zadd(fm.key(:home, viewer.account_id), marked_post.id, marked_post.id) }
    Trends.statuses.add(marked_post, author.account_id)
    reply = mark(Fabricate(:status, account: author.account, text: "#{marker} reply", in_reply_to_id: open_post.id, thread: open_post))
    mention = Fabricate(:mention, account: viewer.account, status: marked_post)
    Fabricate(:notification, account: viewer.account, activity: mention, type: :mention)
    Fabricate(:notification, account: viewer.account, activity: marked_post, type: :status, from_account: author.account)
    StatusPin.create!(account: author.account, status: marked_post)

    {
      public_timeline: -> { get '/api/v1/timelines/public', headers: headers },
      public_local: -> { get '/api/v1/timelines/public', headers: headers, params: { local: true } },
      home_timeline: -> { get '/api/v1/timelines/home', headers: headers },
      tag_timeline: -> { get '/api/v1/timelines/tag/leaktag', headers: headers },
      account_statuses: -> { get "/api/v1/accounts/#{author.account_id}/statuses", headers: headers },
      account_pinned: -> { get "/api/v1/accounts/#{author.account_id}/statuses", headers: headers, params: { pinned: true } },
      status_by_id: -> { get "/api/v1/statuses/#{marked_post.id}", headers: headers },
      status_source: -> { get "/api/v1/statuses/#{marked_post.id}/source", headers: headers },
      context_of_marked: -> { get "/api/v1/statuses/#{marked_post.id}/context", headers: headers },
      context_of_open: -> { get "/api/v1/statuses/#{open_post.id}/context", headers: headers },
      search_resolve: -> { get '/api/v2/search', headers: headers, params: { q: ActivityPub::TagManager.instance.uri_for(marked_post), resolve: true } },
      search_text: -> { get '/api/v2/search', headers: headers, params: { q: marker, type: 'statuses' } },
      trends_statuses: -> { get '/api/v1/trends/statuses', headers: headers },
      notifications_v1: -> { get '/api/v1/notifications', headers: headers },
      notifications_v2: -> { get '/api/v2/notifications', headers: headers },
      notifications_unread: -> { get '/api/v1/notifications/unread_count', headers: headers },
      oembed: -> { get '/api/oembed', params: { url: ActivityPub::TagManager.instance.url_for(marked_post) } },
      reply_by_id: -> { get "/api/v1/statuses/#{reply.id}", headers: headers },
    }
  end

  # pages: HTML, RSS, ActivityPub (always closed, even with a session cookie)
  def page_reads
    {
      profile_html: -> { get "/@#{account_name}" },
      status_html: -> { get "/@#{account_name}/#{marked_post.id}" },
      status_embed: -> { get "/@#{account_name}/#{marked_post.id}/embed" },
      profile_rss: -> { get "/@#{account_name}.rss" },
      status_ap: -> { get ActivityPub::TagManager.instance.uri_for(marked_post), headers: { 'Accept' => 'application/activity+json' } },
      outbox: -> { get "/users/#{account_name}/outbox", params: { page: true }, headers: { 'Accept' => 'application/activity+json' } },
      outbox_all: -> { get "/ap/users/#{author.account_id}/outbox", params: { page: true }, headers: { 'Accept' => 'application/activity+json' } },
      featured: -> { get "/users/#{account_name}/collections/featured", headers: { 'Accept' => 'application/activity+json' } },
      replies: -> { get "/users/#{account_name}/statuses/#{open_post.id}/replies", params: { page: true }, headers: { 'Accept' => 'application/activity+json' } },
      replies_of_marked: -> { get "/users/#{account_name}/statuses/#{marked_post.id}/replies", params: { page: true }, headers: { 'Accept' => 'application/activity+json' } },
    }
  end

  shared_examples 'shows no marked post in the API' do
    it 'lists, finds and resolves nothing of it' do
      api_reads(headers).each do |name, call|
        call.call
        expect_no_mark(response.body, name)
      end
    end

    it 'answers a direct lookup with 404 (never 403) so that nothing is revealed' do
      get "/api/v1/statuses/#{marked_post.id}", headers: headers
      expect(response).to have_http_status(404)
      get "/api/v1/statuses/#{marked_post.id}/context", headers: headers
      expect(response).to have_http_status(404)
    end

    it 'still shows the plain post' do
      get "/api/v1/accounts/#{author.account_id}/statuses", headers: headers
      expect(response.body).to include(open_post.id.to_s)
    end
  end

  context 'with a person who does not pass the gate' do
    let(:headers) { viewer_headers }

    before { stub_viewer_site(adult_subs: ['42']) }

    it_behaves_like 'shows no marked post in the API'
  end

  context 'with a logged-out person' do
    let(:headers) { {} }

    before { stub_viewer_site(adult_subs: %w(42 43)) }

    it_behaves_like 'shows no marked post in the API'

    it 'never asks the website about 18+' do
      get "/api/v1/accounts/#{author.account_id}/statuses"
      expect(a_request(:post, site_url).with { |r| JSON.parse(r.body)['area'] == 'adult' }).to_not have_been_made
    end
  end

  context 'with the website unreachable' do
    let(:headers) { viewer_headers }

    before do
      stub_viewer_site(adult_subs: %w(42 43))
      stub_request(:post, site_url).to_timeout
      RedisConnection.with { |r| r.del('ghostnode:siteapi:down_until') }
    end

    it_behaves_like 'shows no marked post in the API'
  end

  context 'with a panic (website state)' do
    let(:headers) { viewer_headers }

    before { stub_viewer_site(adult_subs: %w(42 43), panic: true) }

    it_behaves_like 'shows no marked post in the API'
  end

  context 'with the gate switched off (GHOSTNODE_GATE unset)' do
    it 'hides marked posts from everybody, nothing is asked' do
      ClimateControl.modify(GHOSTNODE_GATE: nil) do
        get "/api/v1/accounts/#{author.account_id}/statuses"
        expect_no_mark(response.body)
        expect(a_request(:post, site_url)).to_not have_been_made
      end
    end
  end

  context 'with a person behind the gate' do
    let(:headers) { viewer_headers }

    before { stub_viewer_site(adult_subs: %w(42 43)) }

    it 'sees the marked post in the lists and by id' do
      api_reads(headers)
      get "/api/v1/accounts/#{author.account_id}/statuses", headers: headers
      expect(response.body).to include(marked_post.id.to_s)
      get "/api/v1/statuses/#{marked_post.id}", headers: headers
      expect(response).to have_http_status(200)
      expect(response.parsed_body).to include('adult_mark' => true, 'sensitive' => true)
      get '/api/v1/timelines/public', headers: headers
      expect(response.body).to include(marked_post.id.to_s)
      get '/api/v1/notifications', headers: headers
      expect(response.body).to include(marked_post.id.to_s)
    end

    it 'does not show the key on plain posts' do
      get "/api/v1/statuses/#{open_post.id}", headers: headers
      expect(response.parsed_body).to_not have_key('adult_mark')
    end

    it 'closes at once when the website says panic (state.changed) - no stale answer' do
      get "/api/v1/statuses/#{marked_post.id}", headers: headers
      expect(response).to have_http_status(200)
      stub_viewer_site(adult_subs: %w(42 43), panic: true)
      get "/api/v1/statuses/#{marked_post.id}", headers: headers
      expect(response).to have_http_status(404)
    end

    it 'asks the website about 18+ at most once per request' do
      get "/api/v1/accounts/#{author.account_id}/statuses", headers: headers
      expect(a_request(:post, site_url).with { |r| JSON.parse(r.body)['area'] == 'adult' }).to have_been_made.at_most_times(2)
    end
  end

  describe 'pages, feeds and federation' do
    shared_examples 'no marked post on pages' do
      it 'has none of it in HTML, RSS, embeds, ActivityPub, outbox, featured and replies' do
        api_reads(viewer_headers) # builds the fixtures (pin, reply, notifications)
        page_reads.each do |name, call|
          call.call
          expect_no_mark(response.body, name)
        end
      end

      it 'answers the status page and the ActivityPub object with 404' do
        get "/@#{account_name}/#{marked_post.id}"
        expect(response).to have_http_status(404)
        get ActivityPub::TagManager.instance.uri_for(marked_post), headers: { 'Accept' => 'application/activity+json' }
        expect(response).to have_http_status(404)
      end
    end

    context 'when logged out' do
      before { stub_viewer_site(adult_subs: %w(42 43)) }

      it_behaves_like 'no marked post on pages'
    end

    context 'when logged in without the gate' do
      before do
        stub_viewer_site(adult_subs: ['42'])
        sign_in_with_ghostid(viewer)
      end

      it_behaves_like 'no marked post on pages'
    end

    context 'when logged in behind the gate (ActivityPub and RSS stay closed anyway)' do
      before do
        stub_viewer_site(adult_subs: %w(42 43))
        sign_in_with_ghostid(viewer)
      end

      it 'does not give the marked post to a federation request that carries a session cookie' do
        api_reads(viewer_headers)
        %i(status_ap outbox outbox_all featured replies replies_of_marked profile_rss).each do |name|
          page_reads[name].call
          expect_no_mark(response.body, name)
        end
        expect(a_request(:post, site_url).with { |r| JSON.parse(r.body)['area'] == 'adult' }).to_not have_been_made
      end

      it 'shows it on the web page of the person behind the gate (404 stays only for the others)' do
        get "/@#{account_name}/#{marked_post.id}"
        expect(response).to have_http_status(200)
      end
    end

    context 'with the website unreachable' do
      before do
        stub_viewer_site(adult_subs: %w(42 43))
        stub_request(:post, site_url).to_timeout
        RedisConnection.with { |r| r.del('ghostnode:siteapi:down_until') }
      end

      it_behaves_like 'no marked post on pages'
    end

    context 'with a panic' do
      before { stub_viewer_site(adult_subs: %w(42 43), panic: true) }

      it_behaves_like 'no marked post on pages'
    end
  end

  describe 'streaming' do
    let(:spy) { instance_double(Redis, publish: 1, exists?: true) }

    before { stub_viewer_site(adult_subs: %w(42 43)) }

    it 'publishes nothing about a marked post (push update, public streams, hashtags, deletes)' do
      worker = PushUpdateWorker.new
      allow(worker).to receive(:redis).and_return(spy)
      worker.perform(viewer.account_id, marked_post.id)
      expect(spy).to_not have_received(:publish)

      service = FanOutOnWriteService.new
      allow(service).to receive(:redis).and_return(spy)
      service.call(marked_post)
      expect(spy).to_not have_received(:publish).with(/\Atimeline:(public|hashtag)/, anything)

      remover = RemoveStatusService.new
      allow(remover).to receive(:redis).and_return(spy)
      remover.call(marked_post)
      expect(spy).to_not have_received(:publish)
    end

    it 'still publishes plain posts' do
      worker = PushUpdateWorker.new
      allow(worker).to receive(:redis).and_return(spy)
      worker.perform(viewer.account_id, open_post.id)
      expect(spy).to have_received(:publish)
    end
  end

  describe 'moderation' do
    it 'shows the report category only behind the gate' do
      stub_viewer_site(adult_subs: ['42'])
      report = Report.new(account: viewer.account, target_account: author.account)
      report.update_columns(category: Report.categories[:ghostnode_unmarked_sensitive]) if report.save(validate: false)
      Ghostnode::AdultView.open_for!(-> { viewer.account })
      expect(report.reload.category).to eq 'other'
      Ghostnode::AdultView.open_for!(-> { author.account })
      expect(report.reload.category).to eq 'ghostnode_unmarked_sensitive'
    ensure
      Ghostnode::AdultView::State.reset
    end
  end
end
