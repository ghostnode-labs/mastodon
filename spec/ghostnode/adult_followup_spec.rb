# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

# GhostNode (stage R5c): leak tests for the follow-up work on marked posts - hashtags, neutral names, mail and web push, link
# previews and reports. WebMock only (a fake website). Each point is checked without the gate, logged out, while the website is
# unreachable and during a panic - and with an open gate as the counter-check.
RSpec.describe 'Ghostnode marked posts: follow-up', :ghostnode, type: :request do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  let(:site_url) { "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php" }
  let(:author) { ghostnode_user(sub: '42') }
  let(:viewer) { ghostnode_user(sub: '43') }
  let(:marker) { 'MARKEDMARKERTEXT' }
  let(:viewer_headers) { { 'Authorization' => "Bearer #{Fabricate(:accessible_access_token, resource_owner_id: viewer.id, scopes: 'read write follow').token}" } }
  let(:author_headers) { { 'Authorization' => "Bearer #{Fabricate(:accessible_access_token, resource_owner_id: author.id, scopes: 'read write follow').token}" } }

  def mark(status)
    status.update_columns(adult_mark: true, sensitive: true)
    status.tap(&:reload)
  end

  def stub_viewer_site(adult_subs: [], panic: false, perms: [])
    stub_site do |act, body|
      case act
      when 'gate.check'
        ok = body['area'] == 'adult' ? adult_subs.include?(body['sub']) : true
        { 'ok' => ok, 'reason' => ok ? '' : 'denied', 'ttl' => 0 }
      when 'state.get' then { 'ok' => true, 'maintenance' => false, 'panic' => panic, 'adult_off' => panic, 'version' => 1 }
      when 'user.get' then { 'ok' => true, 'found' => true, 'active' => true, 'banned' => false, 'deleted' => false, 'username' => 'u', 'roles' => [], 'perms' => %w(social.access) + perms, 'twofa_ok' => true }
      when 'perm.check' then { 'ok' => perms.include?(body['perm']) }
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

  # the situations in which the gate is closed: name => setup
  def closed_situations
    {
      'without the gate' => -> { stub_viewer_site(adult_subs: []) },
      'during a panic' => -> { stub_viewer_site(adult_subs: %w(42 43), panic: true) },
      'while the website is unreachable' => lambda {
        stub_request(:post, site_url).to_timeout
        Ghostnode::Gate.invalidate_all
      },
    }
  end

  describe 'hashtags' do
    let!(:open_post) { Fabricate(:status, account: author.account, text: 'plain #bothtag', visibility: :public) }
    let!(:marked_post) { mark(Fabricate(:status, account: author.account, text: "#{marker} #onlymarked #bothtag", visibility: :public)) }

    before do
      Tag.find_or_create_by_names(%w(onlymarked bothtag)).each do |tag|
        tag.update!(trendable: true, usable: true, listable: true)
      end
      marked_post.tags << Tag.find_by!(name: 'onlymarked')
      marked_post.tags << Tag.find_by!(name: 'bothtag')
      open_post.tags << Tag.find_by!(name: 'bothtag')
    end

    def stub_unknown_equivalent(body)
      JSON.parse(body).except('url', 'name').keys
    end

    it 'treats a tag that only marked posts use like an unknown tag (page, API, timeline, search, suggestions, featured tags, trends)', :aggregate_failures do
      FeaturedTag.create!(account: author.account, name: 'onlymarked')
      FeaturedTag.create!(account: author.account, name: 'bothtag')
      tag = Tag.find_by!(name: 'onlymarked')
      TagTrend.create!(tag: tag, score: 10, rank: 1, allowed: true, language: 'en')
      Setting.trends = true
      2.times { |i| mark(Fabricate(:status, account: author.account, text: "more #{i} #onlymarked")).tags << tag }

      closed_situations.each do |name, setup|
        setup.call
        # web page: 404 like an unknown tag, open tag still there
        get '/tags/onlymarked'
        expect(response).to have_http_status(404), "#{name}: tag page"
        get '/tags/neverusedtag'
        expect(response).to have_http_status(404)
        get '/tags/bothtag'
        expect(response).to have_http_status(200), "#{name}: open tag page"
        # API: the same answer as for an unknown name
        get '/api/v1/tags/onlymarked', headers: viewer_headers
        marked_answer = response.parsed_body
        get '/api/v1/tags/neverusedtag', headers: viewer_headers
        expect(marked_answer.except('name', 'url')).to eq(response.parsed_body.except('name', 'url')), "#{name}: tag API differs from an unknown tag"
        expect(marked_answer['history']).to eq(response.parsed_body['history'])
        get '/api/v1/timelines/tag/onlymarked', headers: viewer_headers
        expect(response.parsed_body).to eq([])
        # search and suggestions
        get '/api/v2/search', headers: viewer_headers, params: { q: 'onlym', type: 'hashtags' }
        expect(response.body).to_not include('onlymarked'), "#{name}: search"
        get '/api/v2/search', headers: viewer_headers, params: { q: 'bothtag', type: 'hashtags' }
        expect(response.body).to include('bothtag')
        get '/api/v1/trends/tags', headers: viewer_headers
        expect(response.body).to_not include('onlymarked'), "#{name}: trends"
        # featured tags of the author
        get "/api/v1/accounts/#{author.account_id}/featured_tags", headers: viewer_headers
        expect(response.body).to_not include('onlymarked'), "#{name}: featured tags"
        expect(response.body).to include('bothtag')
        get "/ap/users/#{author.account_id}/collections/tags"
        expect(response.body).to_not include('onlymarked')
        get '/api/v1/featured_tags', headers: author_headers
        expect(response.body).to_not include('onlymarked'), "#{name}: own featured tags"
        get '/api/v1/featured_tags/suggestions', headers: author_headers
        expect(response.body).to_not include('onlymarked'), "#{name}: suggestions"
      end
    end

    it 'treats the tag as unknown when logged out' do
      stub_viewer_site(adult_subs: %w(42 43))
      get '/tags/onlymarked'
      expect(response).to have_http_status(404)
      get '/api/v1/tags/onlymarked'
      expect(response.parsed_body['history']).to eq(JSON.parse(get('/api/v1/tags/neverusedtag') && response.body)['history'])
    end

    it 'shows the tag with an open gate (counter-check)' do
      stub_viewer_site(adult_subs: %w(42 43))
      sign_in_with_ghostid viewer
      get '/tags/onlymarked'
      expect(response).to have_http_status(200)
      get '/api/v2/search', headers: viewer_headers, params: { q: 'onlym', type: 'hashtags' }
      expect(response.body).to include('onlymarked')
      get "/api/v1/accounts/#{author.account_id}/featured_tags", headers: viewer_headers
      expect(response.body).to_not include('onlymarked') # no featured tag was created in this example
    end

    it 'shows a tag again as soon as one unmarked post uses it' do
      stub_viewer_site(adult_subs: [])
      tag = Tag.find_by!(name: 'onlymarked')
      get '/tags/onlymarked'
      expect(response).to have_http_status(404)
      open_post.tags << tag
      get '/tags/onlymarked'
      expect(response).to have_http_status(200)
      open_post.update_columns(deleted_at: Time.now.utc)
      get '/tags/onlymarked'
      expect(response).to have_http_status(404)
    end

    it 'answers the tag page of a marked-only tag with an open gate in the feed formats like an unknown one' do
      stub_viewer_site(adult_subs: %w(42 43))
      sign_in_with_ghostid viewer
      get '/tags/onlymarked.rss'
      expect(response).to have_http_status(404)
    end
  end

  describe 'neutral names' do
    OLD_NAMES = %w(adult_mark ghostnode_adult ghostnode_unmarked_sensitive adultSwitchOn adultSwitch COMPOSE_ADULT changeComposeAdultMark ComposeAdultSwitch adult-hint selectAdultHint ghostnode_label).freeze

    def readable_files
      roots = [Rails.root.join('app/javascript')]
      roots << Rails.root.join('public/packs') if Rails.root.join('public/packs').directory?
      roots.flat_map { |root| Dir.glob("#{root}/**/*.{js,jsx,ts,tsx,mjs,json,scss,css,map}") }.reject { |f| f.include?('/emoji/') || f.end_with?('emoji_data.json') || f.end_with?('.map') }
    end

    it 'has none of the old names in the sources, the locale files and the built bundle' do
      readable_files.each do |file|
        text = File.read(file)
        OLD_NAMES.each { |name| expect(text).to_not include(name), "#{file} still contains #{name}" }
      end
    end

    it 'does not accept the old parameter and does not send the old keys' do
      stub_viewer_site(adult_subs: %w(42 43))
      post '/api/v1/statuses', headers: author_headers, params: { status: 'hello', adult_mark: true }
      expect(response).to have_http_status(200)
      expect(Status.unscoped.find(response.parsed_body['id'])).to_not be_adult_mark
      expect(response.body).to_not include('adult')
      post '/api/v1/statuses', headers: author_headers, params: { status: 'hello', gn_flag_k: true }
      expect(response.parsed_body['gn_flag_k']).to be true
      expect(response.body).to_not include('adult')
      get '/api/v1/accounts/verify_credentials', headers: author_headers
      expect(response.parsed_body['source']['gn_meta']).to be true
      expect(response.body).to_not include('adult')
    end
  end

  describe 'mail and web push about marked posts' do
    let(:marked_post) { mark(Fabricate(:status, account: author.account, text: "#{marker} #secrettag https://example.com/page", visibility: :public)) }
    let(:open_post) { Fabricate(:status, account: author.account, text: 'plain visible', visibility: :public) }
    let(:mention_of_marked) { Fabricate(:mention, account: viewer.account, status: marked_post) }
    let(:mention_of_open) { Fabricate(:mention, account: viewer.account, status: open_post) }

    def notification_for(mention)
      Fabricate(:notification, account: viewer.account, activity: mention, type: :mention, from_account: author.account)
    end

    def mail_text(mail)
      [mail.subject, mail.to_s].join("\n")
    end

    it 'sends a neutral mail even to a person behind the gate' do
      stub_viewer_site(adult_subs: %w(42 43))
      marked_post.tags << Tag.find_or_create_by_names('secrettag').first
      mail = NotificationMailer.with(recipient: viewer.account, notification: notification_for(mention_of_marked)).mention
      text = mail_text(mail)
      expect(mail.subject).to eq I18n.t('ghostnode.neutral_notice.subject')
      expect(text).to include('/notifications')
      [marker, 'secrettag', author.account.username, marked_post.id.to_s, 'example.com/page', 'attachment'].each do |word|
        expect(text).to_not include(word), "mail leaked #{word}"
      end
      expect(mail.parts.map(&:content_type).join).to include('text/plain')
    end

    it 'does not thread the neutral mail into the conversation (no In-Reply-To / References, review R5c)' do
      stub_viewer_site(adult_subs: %w(42 43))
      mail = NotificationMailer.with(recipient: viewer.account, notification: notification_for(mention_of_marked)).mention
      mail.message
      expect(mail['In-Reply-To']).to be_nil
      expect(mail['References']).to be_nil
      plain = NotificationMailer.with(recipient: viewer.account, notification: notification_for(mention_of_open)).mention
      plain.message
      expect(plain['In-Reply-To']).to be_present
    end

    it 'leaves marked posts out of the warning mail of a moderation action (review R5c)' do
      warning = Fabricate(:account_warning, target_account: author.account, status_ids: [marked_post.id.to_s, open_post.id.to_s], text: 'warning')
      text = mail_text(UserMailer.warning(author, warning))
      expect(text).to_not include(marker)
      expect(text).to include('plain visible')
    end

    it 'keeps the normal mail for an unmarked post (counter-check)' do
      mail = NotificationMailer.with(recipient: viewer.account, notification: notification_for(mention_of_open)).mention
      expect(mail_text(mail)).to include('plain visible')
    end

    it 'sends a neutral web push payload (title, body, icon) for a marked post' do
      stub_viewer_site(adult_subs: %w(42 43))
      subscription = Fabricate(:web_push_subscription, user: viewer)
      payload = lambda do |notification|
        ActiveModelSerializers::SerializableResource.new(notification, serializer: Web::NotificationSerializer, scope: subscription, scope_name: :current_push_subscription).as_json
      end
      neutral = payload.call(notification_for(mention_of_marked))
      expect(neutral[:title]).to eq I18n.t('ghostnode.neutral_notice.subject')
      expect(neutral.to_json).to_not include(marker)
      expect(neutral.to_json).to_not include(author.account.username)
      expect(neutral.to_json).to_not include(author.account.avatar_static_url) if author.account.avatar_static_url.present?
      plain = payload.call(notification_for(mention_of_open))
      expect(plain[:body]).to include('plain visible')
    end

    it 'creates no mail or push for a person without the gate at all' do
      stub_viewer_site(adult_subs: [])
      mention_of_marked
      expect { NotifyService.new.call(viewer.account, :mention, mention_of_marked) }.to_not change(Notification, :count)
    end
  end

  describe 'link preview' do
    let(:url) { 'http://example.com/html' }

    before do
      stub_request(:get, url).to_return(status: 200, body: '<!doctype html><title>TITLE-OF-THE-LINK</title>', headers: { 'Content-Type' => 'text/html' })
      stub_viewer_site(adult_subs: %w(42 43))
    end

    it 'fetches nothing for a marked post' do
      status = mark(Fabricate(:status, account: author.account, text: "see #{url}", visibility: :public))
      FetchLinkCardService.new.call(status)
      expect(a_request(:get, url)).to_not have_been_made
      expect(status.reload.preview_card).to be_nil
    end

    it 'fetches for an unmarked post (counter-check)' do
      status = Fabricate(:status, account: author.account, text: "see #{url}", visibility: :public)
      FetchLinkCardService.new.call(status)
      expect(a_request(:get, url)).to have_been_made.at_least_once
      expect(status.reload.preview_card&.title).to eq 'TITLE-OF-THE-LINK'
    end

    it 'does not show an existing card any more once the post is marked, and removes it' do
      status = Fabricate(:status, account: author.account, text: "see #{url}", visibility: :public)
      FetchLinkCardService.new.call(status)
      expect(status.reload.preview_card).to be_present
      status.update!(adult_mark: true)
      status.reload
      expect(status.preview_card).to be_nil
      expect(PreviewCardsStatus.where(status_id: status.id)).to be_empty
      expect(ActiveModelSerializers::SerializableResource.new(status, serializer: REST::StatusSerializer, scope: nil, scope_name: :current_user).as_json[:card]).to be_nil
    end
  end

  describe 'reports with marked posts' do
    let(:marked_post) { mark(Fabricate(:status, account: author.account, text: "#{marker} reported", visibility: :public)) }
    let(:open_post) { Fabricate(:status, account: author.account, text: 'plain reported', visibility: :public) }
    let(:reporter) { Fabricate(:account) }
    let(:requests) { [] }

    before do
      stub_site do |act, body|
        requests << body
        { 'ok' => true, 'act' => act }
      end
    end

    # a moderator of the website (social.moderate) with the matching local role
    def moderator(adult_subs:)
      stub_viewer_site(adult_subs: adult_subs, perms: ['social.moderate'])
      user = ghostnode_user(sub: '44')
      key = Ghostnode::Roles.key_for({ 'found' => true, 'active' => true, 'twofa_ok' => true, 'level' => '', 'perms' => ['social.moderate'] })
      give_role(user, Ghostnode::Roles.role_for(key))
      user
    end

    def make_report(ids)
      Report.create!(account: reporter, target_account: author.account, status_ids: ids.map(&:id), comment: 'comment')
    end

    it 'sends a neutral signed notice to the website (report number and count only)' do
      report = make_report([marked_post, open_post])
      Ghostnode::AdultReportWorker.new.perform(report.id)
      expect(requests.size).to eq 1
      body = requests.first
      expect(body['act']).to eq 'report.adult'
      expect(body['rid']).to eq report.id
      expect(body['cnt']).to eq 1
      expect(body.keys.sort).to eq %w(act cnt done n rid sub t ts)
      expect(body['done']).to eq 0
      expect(body.to_json).to_not include(marker)
      expect(a_request(:post, site_url).with { |request| Ghostnode::SiteApi.sig_ok?(request.body, request.headers['X-Gn-Sig'], site_key(Ghostnode::SiteApi::CTX_TO_SITE)) }).to have_been_made
    end

    it 'sends nothing for a report without marked posts' do
      report = make_report([open_post])
      Ghostnode::AdultReportWorker.new.perform(report.id)
      expect(requests).to be_empty
    end

    it 'queues the notice when the report is created and when a reported post is marked later' do
      report = nil
      expect { report = make_report([marked_post]) }.to change(Ghostnode::AdultReportWorker.jobs, :size).by(1)
      Ghostnode::AdultReportWorker.jobs.clear
      later = Fabricate(:status, account: author.account, text: 'later marked', visibility: :public)
      other = make_report([later])
      Ghostnode::AdultReportWorker.jobs.clear
      stub_viewer_site(adult_subs: %w(42))
      Ghostnode::AdultView.internal { later.update!(adult_mark: true) }
      expect(Ghostnode::AdultReportWorker.jobs.map { |job| job['args'] }).to include([other.id])
      expect(report).to be_present
    end

    def server_report(ids)
      Report.create!(account: Account.representative, target_account: author.account, status_ids: ids.map(&:id), category: 'legal', comment: 'server')
    end

    def notify(report)
      Ghostnode::AdultReportWorker.new.perform(report.id)
      requests.last
    end

    it 'marks a report the server filed itself as urgent, with a count of at least 1' do
      expect(notify(server_report([marked_post]))).to include('urg' => 1, 'cnt' => 1, 'done' => 0)
      gone = server_report([open_post])
      expect(notify(gone)).to include('rid' => gone.id, 'urg' => 1, 'cnt' => 1)
    end

    it 'does not mark a report of a person as urgent, whatever its category' do
      report = Report.create!(account: reporter, target_account: author.account, status_ids: [marked_post.id], category: 'legal', comment: 'x')
      expect(notify(report)).to_not have_key('urg')
    end

    it 'sends done when a report is resolved or reopened, with the state at the time of sending' do
      report = make_report([marked_post])
      notify(report)
      Ghostnode::AdultReportWorker.jobs.clear
      expect { report.resolve!(reporter) }.to change(Ghostnode::AdultReportWorker.jobs, :size).by(1)
      expect(notify(report)).to include('done' => 1, 'cnt' => 1)
      expect { report.unresolve! }.to change(Ghostnode::AdultReportWorker.jobs, :size).by(1)
      expect(notify(report)).to include('done' => 0)
      expect { report.assign_to_self!(reporter) }.to_not change(Ghostnode::AdultReportWorker.jobs, :size)
    end

    it 'sends a count of 0 for a resolved report the website knows, and nothing for one it never heard of' do
      report = make_report([marked_post])
      notify(report)
      marked_post.update_columns(adult_mark: false)
      report.resolve!(reporter)
      expect(notify(report)).to include('done' => 1, 'cnt' => 0)
      other = make_report([open_post])
      other.resolve!(reporter)
      requests.clear
      notify(other)
      expect(requests).to be_empty
    end

    it 'queues once more when the report was resolved while the notice was on its way' do
      report = make_report([marked_post])
      stub_site do |act, _body|
        Report.where(id: report.id).update_all(action_taken_at: Time.now.utc)
        { 'ok' => true, 'act' => act }
      end
      Ghostnode::AdultReportWorker.jobs.clear
      Ghostnode::AdultReportWorker.new.perform(report.id)
      expect(Ghostnode::AdultReportWorker.jobs.pluck('args')).to eq [[report.id]]
    end

    it 'repeats once without the new fields for an older website' do
      report = server_report([marked_post])
      stub_site do |_act, body|
        requests << body
        body.key?('done') || body.key?('urg') ? [400, { 'ok' => false, 'error' => 'bad_payload' }] : { 'ok' => true }
      end
      Ghostnode::AdultReportWorker.new.perform(report.id)
      expect(requests.size).to eq 3 # with the GhostID, without it, without the newer fields
      expect(requests.last.keys.sort).to eq %w(act cnt n rid t ts)
    end

    it 'raises for any other refusal without repeating' do
      report = make_report([marked_post])
      stub_site do |_act, body|
        requests << body
        [429, { 'ok' => false, 'error' => 'rate_limited' }]
      end
      expect { Ghostnode::AdultReportWorker.new.perform(report.id) }.to raise_error(Ghostnode::SiteApi::Rejected)
      expect(requests.size).to eq 1
    end

    it 'retries while the website is unreachable (the worker raises)' do
      report = make_report([marked_post])
      stub_request(:post, site_url).to_timeout
      expect { Ghostnode::AdultReportWorker.new.perform(report.id) }.to raise_error(Ghostnode::SiteApi::Unreachable)
    end

    describe 'catch-up' do
      let(:state) { RedisConnection.with { |redis| redis.hgetall(Ghostnode::AdultReportWorker::STATE_KEY) } }

      def later(*reports)
        Report.where(id: reports.map(&:id)).update_all(updated_at: 1.hour.ago)
      end

      # the short pause after a transport failure (SiteApi.trip_circuit) is over
      def site_back
        RedisConnection.with { |redis| redis.del('ghostnode:siteapi:down_until') }
        stub_site do |act, body|
          requests << body
          { 'ok' => true, 'act' => act }
        end
      end

      def site_away
        stub_request(:post, site_url).to_timeout
      end

      def old_site
        stub_site do |_act, body|
          requests << body
          body.key?('done') ? [400, { 'ok' => false, 'error' => 'bad_payload' }] : { 'ok' => true }
        end
      end

      def catch_up
        requests.clear
        Ghostnode::AdultReportCatchupWorker.new.perform
        requests.map { |body| body.slice('rid', 'cnt', 'done', 'urg') }
      end

      it 'sends an open report of the server until the website confirmed it, and nothing after that' do
        report = server_report([marked_post])
        later(report)
        site_away
        expect { Ghostnode::AdultReportCatchupWorker.new.perform }.to_not raise_error
        expect(a_request(:post, site_url)).to have_been_made.once
        site_back
        expect(catch_up).to eq [{ 'rid' => report.id, 'cnt' => 1, 'done' => 0, 'urg' => 1 }]
        expect(state).to eq(report.id.to_s => 'open')
        expect(catch_up).to be_empty
      end

      it 'finds open reports of the server again when Redis was emptied' do
        report = server_report([marked_post])
        notify(report)
        later(report)
        expect(catch_up).to be_empty
        RedisConnection.with { |redis| redis.del(Ghostnode::AdultReportWorker::STATE_KEY, Ghostnode::AdultReportWorker.told_key(report.id)) }
        expect(catch_up.pluck('rid', 'done')).to eq [[report.id, 0]]
      end

      it 'delivers a missed "resolved", for reports of the server and of people' do
        reports = [server_report([marked_post]), make_report([marked_post])]
        reports.each do |report|
          notify(report)
          report.resolve!(reporter)
        end
        site_away
        expect { Ghostnode::AdultReportWorker.new.perform(reports.first.id) }.to raise_error(Ghostnode::SiteApi::Unreachable)
        later(*reports)
        site_back
        expect(catch_up.pluck('rid', 'done')).to eq(reports.map { |report| [report.id, 1] })
        expect(state).to be_empty
        expect(catch_up).to be_empty
      end

      it 'sends a report of the server that was resolved before it could ever be sent' do
        report = server_report([marked_post])
        report.resolve!(reporter)
        later(report)
        expect(catch_up).to eq [{ 'rid' => report.id, 'cnt' => 1, 'done' => 1, 'urg' => 1 }]
        expect(catch_up).to be_empty
      end

      it 'closes a report that was removed together with an account, once' do
        report = server_report([marked_post])
        notify(report)
        report.destroy!
        expect(catch_up).to eq [{ 'rid' => report.id, 'cnt' => 0, 'done' => 1 }]
        expect(catch_up).to be_empty
        expect(Ghostnode::AdultReportWorker.new.perform(report.id)).to be_nil
        expect(requests).to be_empty
      end

      it 'stops at an older website and sends the state again when it is up to date' do
        reports = [server_report([marked_post]), server_report([open_post])]
        later(*reports)
        old_site
        full = { 'rid' => reports.first.id, 'cnt' => 1, 'done' => 0, 'urg' => 1 }
        expect(catch_up).to eq [full, full, { 'rid' => reports.first.id, 'cnt' => 1 }] # with and without the GhostID, then the oldest form
        site_back
        expect(catch_up.pluck('rid', 'urg')).to eq(reports.map { |report| [report.id, 1] })
        expect(catch_up).to be_empty
      end

      it 'leaves new reports to the normal job, skips one that is refused and does not touch unsent reports of people' do
        fresh = server_report([marked_post])
        first, second = Array.new(2) { server_report([marked_post]) }
        later(first, second, make_report([open_post]), make_report([marked_post]))
        stub_site do |act, body|
          requests << body
          body['rid'] == first.id ? [500, { 'ok' => false, 'error' => 'internal' }] : { 'ok' => true, 'act' => act }
        end
        expect(catch_up.pluck('rid')).to eq [first.id, second.id]
        later(fresh)
        expect(catch_up.pluck('rid')).to eq [fresh.id, first.id].sort
      end

      it 'logs no numbers' do
        report = server_report([marked_post])
        later(report)
        site_away
        allow(Rails.logger).to receive(:warn)
        Ghostnode::AdultReportCatchupWorker.new.perform
        expect(Rails.logger).to have_received(:warn).with('ghostnode reports: catch-up stopped (Ghostnode::SiteApi::Unreachable)')
      end

      it 'is part of the schedule' do
        schedule = YAML.load_file(Rails.root.join('config', 'sidekiq.yml'), permitted_classes: [Symbol])
        expect(schedule.dig(:scheduler, :schedule, 'ghostnode_adult_report_catchup', 'class')).to eq 'Ghostnode::AdultReportCatchupWorker'
      end
    end

    it 'shows a moderator without the gate no marked post, no count and the neutral note' do
      report = make_report([marked_post, open_post])
      admin = moderator(adult_subs: %w(42))
      sign_in_with_ghostid admin
      get "/admin/reports/#{report.id}"
      expect(response).to have_http_status(200)
      expect(response.body).to_not include(marker)
      expect(response.body).to_not include(marked_post.id.to_s)
      expect(response.body).to include(I18n.t('ghostnode.neutral_notice.report_elsewhere'))
      expect(response.body).to include('plain reported')
      get '/admin/reports'
      expect(response.body).to_not include(I18n.t('ghostnode.neutral_notice.report_elsewhere'))
    end

    it 'shows a moderator behind the gate the marked post and no note (counter-check)' do
      report = make_report([marked_post, open_post])
      admin = moderator(adult_subs: %w(42 44))
      sign_in_with_ghostid admin
      get "/admin/reports/#{report.id}"
      expect(response.body).to include(marker)
      expect(response.body).to_not include(I18n.t('ghostnode.neutral_notice.report_elsewhere'))
    end

    it 'lists only the unmarked posts in the reporter API answer without the gate' do
      report = make_report([marked_post, open_post])
      stub_viewer_site(adult_subs: [])
      expect(REST::ReportSerializer.new(report).status_ids).to eq([marked_post.id.to_s, open_post.id.to_s]) # worker/console: not restricted
      Ghostnode::AdultView.open_for!(-> { viewer.account })
      expect(REST::ReportSerializer.new(report).status_ids).to eq([open_post.id.to_s])
    ensure
      Ghostnode::AdultView::State.reset
    end
  end
end
