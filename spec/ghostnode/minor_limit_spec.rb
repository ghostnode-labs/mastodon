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
      'childhood memories', 'カロリー', 'ロリータ', 'フロリダ', 'クロリンデ', 'プロリーグ', 'ポロリ', 'ペドロ',
      'R-18 中学生以下は閲覧禁止', '小学生・中学生は閲覧しないでください', '子供は見ないで', '児童は閲覧禁止', 'Shota Aizawa',
      'not suitable for teens', 'unsuitable for children and teens', 'teens please leave', 'if you are a teen, go away'
    ].each do |label|
      it "allows #{label}" do
        expect(hit?(warnings: [label], texts: [label], adult: true)).to be false
      end
    end

    ['#NoMinors', '#MinorsDNI', '#nolicon', '#lolita', '#BabyGirl', '#Cubism', '#フロリダ', '#ShotaAizawa'].each do |tag|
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

    it 'does not take the programming language for a label' do
      expect(hit?(hashtags: %w(js javascript), warnings: ['NSFW language'], adult: true)).to be false
      expect(hit?(hashtags: %w(js), warnings: ['NSFW'], adult: true)).to be true
    end

    it 'does not take names for a label on a sensitive post' do
      expect(hit?(hashtags: %w(ShotaImanaga LoliRock), sensitive: true)).to be false
      expect(hit?(hashtags: %w(LoliRock), adult: true)).to be true
    end
  end

  # removing a copy is final: talking about the subject is not a hit
  describe 'news, law, server rules and prevention outside of 18+' do
    [
      'Reddit banned r/jailbait after press reports', 'a new law on lolicon', 'server rules: lolicon and shotacon are banned',
      'we defederated a server that hosted lolicon', '児童ポルノ禁止法違反の疑いで逮捕', 'ロリコンという言葉の意味'
    ].each do |text|
      it "allows #{text}" do
        expect(hit?(texts: [text])).to be false
        expect(hit?(texts: [text], adult: true)).to be true
      end
    end

    it 'allows the legal terms as hashtags of news and prevention, also with a picture' do
      ['Polizei: Razzia und zwei Festnahmen', 'Prävention und Hilfe für Betroffene', 'Le tribunal a condamné un homme'].each do |text|
        expect(hit?(hashtags: %w(Kinderpornografie), texts: [text], media: true)).to be false
      end
      expect(hit?(hashtags: %w(Kinderpornografie), texts: ['x'])).to be true
      expect(hit?(hashtags: %w(Pédopornographie), texts: ['x'])).to be true
      expect(hit?(hashtags: %w(Kinderpornografie), texts: ['Razzia'], adult: true)).to be true
    end

    it 'has no exception for a picture, a hashtag of the main list or an offer' do
      expect(hit?(texts: ['a law on lolicon'], media: true)).to be true
      expect(hit?(hashtags: %w(lolicon), texts: ['a law against it'])).to be true
      expect(hit?(texts: ['childporn, dm me, no police'])).to be true
      expect(hit?(texts: ['childporn news t.me/x'])).to be true
    end
  end

  describe 'clear cases' do
    [
      'lolicon', 'shotacon', 'toddlercon', 'jailbait', 'cubporn', 'childporn', 'pedoporn', 'loliporn', 'ｌｏｌｉｃｏｎ', 'l0licon',
      'l o l i c o n', "loli\u200Bcon", 'lоlicоn', '児童ポルノ', 'teenloli'
    ].each do |term|
      it "counts #{term.inspect} everywhere" do
        expect([hit?(texts: [term]), hit?(hashtags: [term]), hit?(warnings: [term])]).to eq [true, true, true]
      end
    end

    it 'counts the Japanese words for a person as a hashtag, with media or on an 18+ post' do
      expect([hit?(hashtags: ['ロリコン']), hit?(texts: ['ロリコン'], media: true), hit?(texts: ['ロリコン'], adult: true)]).to eq [true, true, true]
      expect(hit?(texts: ['ロリコン'])).to be false
    end

    ['R18 ロリ 転載禁止', 'R18 小学生 無断転載禁止', 'R18 ガチロリ', 'R18 ペドロリ', 'NSFW if you are a loli fan'].each do |warning|
      it "still counts #{warning}" do
        expect(hit?(warnings: [warning], adult: true)).to be true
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
      held = Sidekiq::Testing.inline! { post_text('something #lolicon') }
      expect { Ghostnode::MinorHold.release!(stored(held), by: author) }.to raise_error(Ghostnode::MinorHold::NotAllowed)

      stub_gate(open: false)
      expect { Ghostnode::MinorHold.release!(stored(held), by: moderator) }.to raise_error(Ghostnode::MinorHold::NotAllowed)

      stub_gate(open: true)
      Ghostnode::MinorHold.release!(stored(held), by: moderator)
      expect([stored(held).deleted_at, stored(held).adult_mark?]).to eq [nil, false]

      Ghostnode::AdultSweep.restart
      stored(held).update!(trendable: false)
      Sidekiq::Testing.inline! { Ghostnode::AdultSweep.step }
      expect(stored(held).deleted_at).to be_nil
      expect(Report.unresolved.where(target_account: author.account)).to_not exist
    end

    it 'gives a released post back as it was: delivered, counted, still marked when it was marked' do
      marked = Sidekiq::Testing.inline! { post_text('#teen', adult_mark: true) }
      plain = Sidekiq::Testing.inline! { post_text('#lolicon') }
      count = author.account.reload.statuses_count
      expect([marked, plain].map { |status| stored(status).deleted_at.present? }).to eq [true, true]

      [marked, plain].each { |status| Ghostnode::MinorHold.release!(stored(status), by: moderator) }

      expect([stored(marked).adult_mark?, stored(plain).adult_mark?]).to eq [true, false]
      expect(author.account.reload.statuses_count).to eq count + 1
      expect(DistributionWorker).to have_enqueued_sidekiq_job(plain.id)
      expect(ActivityPub::DistributionWorker).to have_enqueued_sidekiq_job(plain.id)
      expect(ActivityPub::DistributionWorker).to_not have_enqueued_sidekiq_job(marked.id)
    end

    it 'keeps the mark when nobody knows any more whether the post had it' do
      held = Sidekiq::Testing.inline! { post_text('#lolicon') }
      redis.del(Ghostnode::MinorHold.unmarked_key(held.id))
      Ghostnode::MinorHold.release!(stored(held), by: moderator)
      expect(stored(held).adult_mark?).to be true
    end

    it 'tells the author neutrally, without content' do
      emails = capture_emails { Sidekiq::Testing.inline! { post_text('#lolicon') } }.select { |mail| mail.to == [author.email] }
      expect(emails.size).to eq 1
      # only what the person reads: the headers hold random addresses and part boundaries, the body the time of the post
      mail = emails.first
      read = [mail.subject, *mail.parts.map { |part| part.decoded }].join(' ').gsub(/\d{1,4}[-.:]\d{1,2}([-.:]\d{1,4})?/, ' ')
      expect(read).to_not match(/lolicon|18 ?\+|\b18\b|adult|erwachsen/i)
    end

    it 'checks the options of a new and of an edited poll' do
      poll = { options: %w(lolicon other), expires_in: 1.day.to_i, multiple: false, hide_totals: false }
      status = post_text('poll', poll: poll)
      expect(stored(status).deleted_at).to be_present

      other = post_text('poll', poll: poll.merge(options: %w(a b)))
      UpdateStatusService.new.call(other, author.account.id, poll: poll)
      expect(stored(other).deleted_at).to be_present
    end

    it 'survives the 30-day clean-up until somebody decides' do
      held = Sidekiq::Testing.inline! { post_text('#lolicon') }
      gone = Fabricate(:status, account: author.account)
      [held, gone].each { |status| stored(status).update_columns(deleted_at: 40.days.ago) }

      Sidekiq::Testing.inline! { Scheduler::UserCleanupScheduler.new.perform }

      expect(Status.unscoped.where(id: [held.id, gone.id]).pluck(:id)).to eq [held.id]
    end

    it 'does not offer a post its author deleted' do
      status = Fabricate(:status, account: author.account, text: '#lolicon')
      report = Fabricate(:report, target_account: author.account, status_ids: [status.id])
      stored(status).update_columns(deleted_at: Time.now.utc)
      expect(Ghostnode::MinorHold.held(report)).to be_empty
    end

    it 'keeps a report about a removed copy, with the address of the original' do
      remote_account = Fabricate(:account, domain: 'remote.test', protocol: :activitypub)
      remote = Fabricate(:status, account: remote_account, local: false, uri: 'https://remote.test/s/9', text: 'REMOTEWORDS', spoiler_text: 'lolicon')
      report = Fabricate(:report, target_account: remote_account, status_ids: [remote.id])

      Ghostnode::MinorHold.remove_remote!(remote)

      expect(Status.unscoped.where(id: remote.id)).to_not exist
      expect(report.reload.status_ids).to eq [remote.id]
      expect(report.notes.pluck(:content)).to contain_exactly(include('https://remote.test/s/9').and(not_include('REMOTEWORDS')))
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
    it 'passes on to the stored replies of the same person and of other servers' do
      parent = Fabricate(:status)
      reply = Fabricate(:status, account: parent.account, thread: parent, in_reply_to_id: parent.id)
      deeper = Fabricate(:status, account: Fabricate(:account, domain: 'remote.test'), thread: reply, in_reply_to_id: reply.id)

      Sidekiq::Testing.inline! { Ghostnode::AdultMark.apply!(parent) }

      expect([reply, deeper].map { |s| Status.unscoped.find(s.id).adult_mark? }).to eq [true, true]
    end

    it 'cannot be used to hide or withdraw what other local people answered or quoted' do
      remote = Fabricate(:account, domain: 'remote.test', protocol: :activitypub, inbox_url: 'https://remote.test/inbox', uri: 'https://remote.test/u')
      original = Fabricate(:status, account: remote, local: false, uri: 'https://remote.test/s/1')
      someone = Fabricate(:user).account
      Fabricate(:account, domain: 'remote.test', protocol: :activitypub, inbox_url: 'https://remote.test/inbox').follow!(someone)
      reply = Fabricate(:status, account: someone, thread: original, in_reply_to_id: original.id)
      quoting = Fabricate(:status, account: someone)
      Quote.create!(status: quoting, quoted_status: original, state: :accepted)

      Ghostnode::AdultMark.apply!(original)
      Ghostnode::AdultRepliesWorker.drain
      mails = capture_emails { Sidekiq::ActiveJob::Wrapper.drain }
      stored = Status.unscoped.find(reply.id)
      stored.update!(text: 'edited', edited_at: Time.now.utc)

      expect(Status.unscoped.find(reply.id).adult_mark?).to be false
      expect(Status.unscoped.find(quoting.id).adult_mark?).to be true # it shows the quoted post
      expect(ActivityPub::DeliveryWorker.jobs).to be_empty
      expect(mails.map(&:to)).to eq [[someone.user_email]]
      Ghostnode::AdultMark.retract(quoting) # there would have been somebody to tell
      expect(ActivityPub::DeliveryWorker.jobs).to_not be_empty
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
