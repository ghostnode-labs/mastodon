# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

# GhostNode (stage R5e): the hard limit. Only terms, no written-out content.
RSpec.describe 'Ghostnode hard limit', :ghostnode, type: :request do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  before { stub_gate(open: true) }

  def stub_gate(open:)
    stub_site do |act, body|
      case act
      when 'gate.check'
        ok = body['area'] != 'adult' || open
        { 'ok' => ok, 'reason' => ok ? '' : 'denied', 'ttl' => 0 }
      when 'state.get' then { 'ok' => true, 'maintenance' => false, 'panic' => false, 'adult_off' => false, 'version' => 1 }
      when 'user.get' then { 'ok' => true, 'found' => true, 'active' => true, 'banned' => false, 'deleted' => false, 'username' => 'u', 'roles' => [], 'level' => 'admin', 'perms' => [], 'twofa_ok' => true }
      when 'perm.check' then { 'ok' => true }
      else { 'ok' => true, 'id' => 1 }
      end
    end
    Ghostnode::Gate.invalidate_all
  end

  def hit?(**)
    Ghostnode::MinorLimit.hit?(**)
  end

  describe 'harmless wording never counts, also on an 18+ post' do
    [
      'no minors', 'Minors DNI', 'minors do not interact', 'no underage', '18+ only', 'keine Minderjährigen', 'No minors or kids!',
      'no loli, no shota', 'loli/shota DNI', 'under 18 will be blocked', '18+ only, no children', 'pas de mineurs', 'nicht für Kinder',
      'kids and teens DNI', 'anti lolicon', 'lolita fashion', 'lollipop', 'Shotaro fanart', 'cubic art', 'minor spoilers', 'babygirl', 'just kidding',
      'childhood memories', 'カロリー', 'ロリータ'
    ].each do |label|
      it "allows #{label}" do
        expect(hit?(warnings: [label], texts: [label], adult: true)).to be false
      end
    end

    ['#NoMinors', '#MinorsDNI', '#nolicon', '#lolita', '#BabyGirl', '#Cubism'].each do |tag|
      it "allows the hashtag #{tag}" do
        expect(hit?(hashtags: [tag], adult: true)).to be false
      end
    end

    %w(cubs cub teen child baby minor jk).each do |word|
      it "allows #{word} outside of 18+" do
        expect(hit?(hashtags: [word], warnings: [word], texts: [word], sensitive: true)).to be false
      end
    end

    it 'does not count everyday words in the running text of an 18+ post' do
      expect(hit?(texts: ['cubs young child kid baby teen minor underage drinking'], adult: true)).to be false
    end
  end

  describe 'clear cases' do
    [
      'lolicon', 'shotacon', 'toddlercon', 'jailbait', 'cubporn', 'childporn', 'pedoporn', 'loliporn', 'ｌｏｌｉｃｏｎ', 'l0licon',
      'l o l i c o n', "loli\u200Bcon", "lоlicоn", 'ロリコン', '児童ポルノ', 'teenloli'
    ].each do |term|
      it "counts #{term.inspect} everywhere" do
        expect([hit?(texts: [term]), hit?(hashtags: [term]), hit?(warnings: [term])]).to eq [true, true, true]
      end
    end

    %w(loli shota sh0ta CuteLoli).each do |term|
      it "counts the hashtag #{term} on a sensitive post" do
        expect(hit?(hashtags: [term], sensitive: true)).to be true
        expect(hit?(hashtags: [term])).to be false
      end
    end

    %w(cub cubs teen underage child kids young female_child kinderporno 幼女 schoolgirl ageplay).each do |term|
      it "counts the hashtag #{term} on an 18+ post" do
        expect(hit?(hashtags: [term], adult: true)).to be true
      end
    end

    it 'counts labels and words of the narrower lists on an 18+ post' do
      expect(hit?(warnings: ['NSFW teen'], adult: true)).to be true
      expect(hit?(texts: ['preteen'], adult: true)).to be true
      expect(hit?(warnings: ['no minors, but loli'], adult: true)).to be true
    end
  end

  describe 'local posts' do
    let(:author) { ghostnode_user(sub: '50') }
    let(:moderator) { give_role(ghostnode_user(sub: '51'), Ghostnode::Roles.role_for(Ghostnode::Roles.key_for({ 'found' => true, 'active' => true, 'twofa_ok' => true, 'level' => 'admin', 'perms' => [] }))) }
    let(:token) { Fabricate(:accessible_access_token, resource_owner_id: author.id, scopes: 'read write') }
    let(:headers) { { 'Authorization' => "Bearer #{token.token}" } }

    def post_text(text, **)
      PostStatusService.new.call(author.account, text: text, **)
    end

    def stored(status)
      Status.unscoped.find(status.id)
    end

    it 'hides a new post for everybody, keeps it and reports it' do
      status = Sidekiq::Testing.inline! { post_text('#lolicon') }

      expect(stored(status).deleted_at).to be_present
      expect(stored(status).adult_mark?).to be true
      expect(Status.where(id: status.id)).to_not exist
      get "/api/v1/statuses/#{status.id}", headers: headers
      expect(response).to have_http_status(404)
      report = Report.find_by(target_account: author.account)
      expect([report.account, report.category, report.status_ids]).to eq [Account.representative, 'legal', [status.id]]
      expect(report.comment).to_not include('lolicon')
      expect(Ghostnode::AdultFederation.blocked?(JSON.generate(id: ActivityPub::TagManager.instance.uri_for(stored(status))))).to be true
    end

    it 'answers the API normally and shows the held post nowhere' do
      Sidekiq::Testing.inline! { post '/api/v1/statuses', headers: headers, params: { status: 'x #lolicon' } }
      expect(response).to have_http_status(200)
      id = response.parsed_body['id']

      get "/api/v1/accounts/#{author.account_id}/statuses", headers: headers
      expect(response.body).to_not include(id)
      get '/api/v1/timelines/public', headers: headers
      expect(response.body).to_not include(id)
    end

    it 'leaves a harmless post alone' do
      status = post_text('no minors, 18+ only')
      expect(stored(status).deleted_at).to be_nil
    end

    it 'holds a post that an edit makes forbidden' do
      status = post_text('fine')
      Sidekiq::Testing.inline! { UpdateStatusService.new.call(status, author.account.id, text: '#shotacon') }
      expect(stored(status).deleted_at).to be_present
      expect(Report.where(target_account: author.account).count).to eq 1
    end

    it 'lets only report rights with the gate release or delete, and keeps a released post released' do
      held = Sidekiq::Testing.inline! { post_text('a news item about lolicon bans') }
      expect { Ghostnode::MinorHold.release!(stored(held), by: author) }.to raise_error(Ghostnode::MinorHold::NotAllowed)

      stub_gate(open: false)
      expect { Ghostnode::MinorHold.release!(stored(held), by: moderator) }.to raise_error(Ghostnode::MinorHold::NotAllowed)

      stub_gate(open: true)
      Ghostnode::MinorHold.release!(stored(held), by: moderator)
      expect([stored(held).deleted_at, stored(held).adult_mark?]).to eq [nil, false]

      Ghostnode::AdultSweep.restart
      stored(held).update!(trendable: false)
      expect(stored(held).deleted_at).to be_nil
    end

    it 'shows the decision on the report page only behind the gate' do
      held = Sidekiq::Testing.inline! { post_text('#lolicon') }
      report = Report.find_by(target_account: author.account)
      allow(Ghostnode::Gate).to receive(:login_method_for).and_return('oidc')
      sign_in moderator

      get "/admin/reports/#{report.id}"
      expect(response.body).to include("/admin/held_posts/#{held.id}")

      stub_gate(open: false)
      get "/admin/reports/#{report.id}"
      expect(response.body).to_not include('/admin/held_posts/')
      delete "/admin/held_posts/#{held.id}"
      expect(response).to have_http_status(404)

      stub_gate(open: true)
      delete "/admin/held_posts/#{held.id}"
      expect(Status.unscoped.where(id: held.id)).to_not exist
    end

    it 'holds stored local posts and removes stored copies of other servers' do
      local = Fabricate(:status, account: author.account)
      local.update_columns(text: '#jailbait')
      remote_account = Fabricate(:account, domain: 'remote.test', protocol: :activitypub)
      remote = Fabricate(:status, account: remote_account, local: false, uri: 'https://remote.test/s/1', spoiler_text: 'lolicon')
      media = Fabricate(:media_attachment, account: remote_account, status: remote, remote_url: 'https://remote.test/a.png')
      harmless = Fabricate(:status, account: remote_account, local: false, uri: 'https://remote.test/s/2', text: 'cubs won, no minors')
      Ghostnode::AdultSweep.restart

      Sidekiq::Testing.inline! { Ghostnode::AdultSweep.step }

      expect(Status.unscoped.where(id: remote.id)).to_not exist
      expect(MediaAttachment.where(id: media.id)).to_not exist
      expect(stored(local).deleted_at).to be_present
      expect(Report.where(target_account: author.account).count).to eq 1
      expect(stored(harmless).deleted_at).to be_nil
    end
  end

  describe 'a mark that arrives later' do
    it 'passes on to the stored replies' do
      parent = Fabricate(:status)
      reply = Fabricate(:status, thread: parent, in_reply_to_id: parent.id)
      deeper = Fabricate(:status, thread: reply, in_reply_to_id: reply.id)

      Sidekiq::Testing.inline! { Ghostnode::AdultMark.apply!(parent) }

      expect([reply, deeper].map { |s| Status.unscoped.find(s.id).adult_mark? }).to eq [true, true]
    end

    it 'sends a delete event only to connected people without the gate' do
      with_gate = ghostnode_user(sub: '61')
      without = ghostnode_user(sub: '62')
      stub_site do |act, body|
        case act
        when 'gate.check' then { 'ok' => body['area'] != 'adult' || body['sub'] == '61', 'reason' => '', 'ttl' => 0 }
        when 'state.get' then { 'ok' => true, 'maintenance' => false, 'panic' => false, 'adult_off' => false, 'version' => 1 }
        else { 'ok' => true }
        end
      end
      Ghostnode::Gate.invalidate_all
      status = Fabricate(:status)
      [with_gate, without].each { |u| redis.set("subscribed:timeline:#{u.account_id}", '1') }
      published = []
      allow_any_instance_of(Redis).to receive(:publish) { |_, channel, message| published << [channel, message] } # rubocop:disable RSpec/AnyInstance

      Ghostnode::AdultStreamWorker.new.perform(status.id)

      expect(published).to eq [["timeline:#{without.account_id}", JSON.generate(event: :delete, payload: status.id.to_s)]]
    end
  end
end
