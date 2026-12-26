# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

# GhostNode (stage X4a): the signed call "peer.list" of the website. WebMock only (a fake website), no real account.
RSpec.describe Ghostnode::PeerList, :ghostnode do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  after { FileUtils.rm_rf(Rails.root.join('tmp', 'ghostnode_private_media')) }

  let(:author) { ghostnode_user(sub: '42') }
  let(:viewer) { ghostnode_user(sub: '43') }

  def stub_gate(adult_subs: %w(42 43), panic: false)
    stub_site do |act, body|
      case act
      when 'gate.check'
        ok = body['area'] == 'adult' ? adult_subs.include?(body['sub']) : true
        { 'ok' => ok, 'reason' => ok ? '' : 'denied', 'ttl' => 0 }
      when 'state.get' then { 'ok' => true, 'maintenance' => false, 'panic' => panic, 'adult_off' => panic, 'version' => 1 }
      when 'audit.write' then { 'ok' => true, 'id' => 1 }
      else { 'ok' => false, 'error' => 'unknown_act' }
      end
    end
    Ghostnode::Gate.invalidate_all
  end

  before { stub_gate }

  def make(account = author.account, **attrs)
    text = attrs.delete(:text)
    status = Fabricate(:status, account: account, text: 'hello', **attrs.except(:mark))
    status.update_columns(text: text) if text # longer than the posting limit of the test instance is fine here
    status.update_columns(adult_mark: attrs.fetch(:mark, true), sensitive: true) if attrs.fetch(:mark, true)
    status
  end

  def list(viewer_sub: viewer && '43', subs: ['42'], before: '', limit: 20)
    described_class.call('viewer' => viewer_sub, 'subs' => subs, 'before' => before, 'limit' => limit)
  end

  def ids(answer) = answer['items'].pluck('id')

  it 'gives the marked local public posts of the named accounts, newest first' do
    a = make
    b = make
    answer = list
    expect(answer['linked']).to be true
    expect(ids(answer)).to eq [b.id.to_s, a.id.to_s]
    expect(answer['items'].first).to include('sub' => '42', 'user' => author.account.username, 'text' => 'hello', 'media' => [], 'video' => false)
  end

  it 'gives the time of the last edit, null for a post that was never edited' do
    fresh = make
    edited = make
    edited.update_columns(edited_at: Time.utc(2026, 1, 2, 3, 4, 5))
    items = list['items'].index_by { |item| item['id'] }
    expect(items[fresh.id.to_s]).to include('edited_at' => nil)
    expect(items[edited.id.to_s]).to include('edited_at' => Time.utc(2026, 1, 2, 3, 4, 5).to_i)
  end

  it 'never gives unmarked, unlisted, private, direct, reply, boost, quote, removed or foreign posts' do
    good = make
    make(mark: false)
    make(visibility: :unlisted)
    make(visibility: :private)
    make(visibility: :direct)
    make(thread: good)
    make(reblog: good, text: '')
    quoting = make
    Fabricate(:quote, status: quoting, quoted_status: good, state: :accepted)
    removed = make
    removed.update_columns(deleted_at: Time.now.utc)
    remote = Fabricate(:account, domain: 'other.example', username: 'far')
    foreign = make(remote)
    foreign.update_columns(local: false)
    Identity.create!(user: Fabricate(:user, account: Fabricate(:account, username: 'x_far')), provider: 'openid_connect', uid: '99')
    expect(ids(list(subs: %w(42 99)))).to eq [good.id.to_s]
  end

  it 'never gives a marked post of another server, even if the account would carry a named GhostID' do
    remote = Fabricate(:account, domain: 'other.example', username: 'far2')
    user = Fabricate(:user)
    user.update_columns(account_id: remote.id)
    Identity.create!(user: user, provider: 'openid_connect', uid: '77')
    status = make(remote)
    status.update_columns(local: false)
    expect(ids(list(subs: ['77']))).to eq []
  end

  it 'gives nothing to a viewer who does not pass the gate, during a panic, without an account or when the website is silent' do
    make
    stub_gate(adult_subs: %w(42))
    expect(list).to eq('linked' => false, 'items' => [], 'more' => false)
    stub_gate(panic: true)
    expect(list['items']).to eq []
    stub_gate
    expect(list(viewer_sub: '555')).to eq('linked' => false, 'items' => [], 'more' => false)
    stub_request(:post, "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php").to_timeout
    Ghostnode::Gate.invalidate_all
    expect(list['linked']).to be false
  end

  it 'leaves out suspended, limited and disabled authors and blocked or muted ones' do
    make
    expect(ids(list).size).to eq 1
    author.account.update!(silenced_at: Time.now.utc)
    expect(ids(list)).to eq []
    author.account.update!(silenced_at: nil, suspended_at: Time.now.utc)
    expect(ids(list)).to eq []
    author.account.update!(suspended_at: nil)
    author.update!(disabled: true)
    expect(ids(list)).to eq []
    author.update!(disabled: false)
    viewer.account.block!(author.account)
    expect(ids(list)).to eq []
    viewer.account.unblock!(author.account)
    author.account.block!(viewer.account)
    expect(ids(list)).to eq []
    author.account.unblock!(viewer.account)
    viewer.account.mute!(author.account)
    expect(ids(list)).to eq []
  end

  it 'pages with "before" and says whether there is more' do
    posts = Array.new(3) { make }
    first = list(limit: 2)
    expect(ids(first)).to eq [posts[2].id.to_s, posts[1].id.to_s]
    expect(first['more']).to be true
    rest = list(limit: 2, before: first['last'])
    expect(ids(rest)).to eq [posts[0].id.to_s]
    expect(rest['more']).to be false
  end

  it 'gives pictures only as signed addresses of the private storage, bound to the viewer' do
    media = Fabricate(:media_attachment, account: author.account)
    status = make
    media.update!(status_id: status.id, description: 'a tree')
    Ghostnode::PrivateMedia.sync_status(status)
    picture = list['items'].first['media'].first
    expect(picture['alt']).to eq 'a tree'
    expect(picture['path']).to match(%r{\A/gn/m/#{media.id}/f/(small|original)/[0-9]+/#{viewer.account.id}/[A-Za-z0-9_-]{43}\z})
    media.update_columns(ghostnode_private: false)
    expect(list['items'].first['media']).to eq []
  end

  it 'leaves out a marked post of a local account that is not itself local' do
    status = make
    expect(ids(list)).to eq [status.id.to_s]
    status.update_columns(local: false, uri: 'https://other.example/p/1')
    expect(ids(list)).to eq []
  end

  it 'leaves out a post over the hard limit, even when it was stored without being held' do
    status = make(text: 'holiday #lolicon')
    expect(Ghostnode::MinorHold.hit?(status.reload)).to be true
    expect(ids(list)).to eq []
  end

  it 'gives everything the post says in full for checking, or leaves the post out' do
    media = Array.new(5) { |i| Fabricate(:media_attachment, account: author.account, description: "picture #{i}") }
    media[0].update_columns(description: "#{'a ' * 750}TAILWORD")
    status = make(text: "#{'b ' * 800}LASTWORD", spoiler_text: 'warn')
    media.each { |m| m.update_columns(status_id: status.id) }
    status.update_columns(ordered_media_attachment_ids: media.map(&:id))
    poll = Fabricate(:poll, account: author.account, status: status, options: %w(POLLWORD other))
    status.update_columns(poll_id: poll.id)
    check = list['items'].first['check']
    expect(check).to include('warn', 'LASTWORD', 'TAILWORD', 'picture 4', 'POLLWORD')
    status.update_columns(text: 'c ' * 12_000)
    expect(ids(list)).to eq []
  end

  it 'does not run more queries for more authors or posts' do
    make
    count = lambda do |subs|
      queries = 0
      callback = ->(*, payload) { queries += 1 unless %w(SCHEMA TRANSACTION CACHE).include?(payload[:name]) }
      ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') { list(subs: subs) }
      queries
    end
    one = count.call(['42'])
    others = Array.new(6) { |i| ghostnode_user(sub: (100 + i).to_s) }
    others.each { |user| 2.times { make(user.account) } }
    expect(count.call(['42', *(100..105).map(&:to_s)])).to be <= one + 2
  end

  it 'gives the content warning with the text, a note for videos, and the full text for checking when it shortens it' do
    status = make(text: 'a' * 1500, spoiler_text: 'warn')
    item = list['items'].first
    expect(item['id']).to eq status.id.to_s
    expect(item['text'].length).to eq 1000
    expect(item['text']).to start_with('warn')
    expect(item['check'].length).to eq 1506
    short = make(text: 'tiny')
    expect(list['items'].first).to include('id' => short.id.to_s, 'check' => 'tiny')
  end

  it 'keeps the answer under the byte limit' do
    stub_const('Ghostnode::PeerList::MAX_BYTES', 3_000)
    3.times { make(text: 'x' * 900) }
    answer = list
    expect(answer['items'].size).to be < 3
    expect(answer['more']).to be true
    expect(answer['last']).to eq answer['items'].last['id']
  end

  it 'refuses bad arguments' do
    [{ viewer_sub: 'x' }, { subs: [] }, { subs: ['1'] * 101 }, { subs: ['abc'] }, { before: 'x' }, { limit: 0 }, { limit: 21 }, { limit: '5' }].each do |bad|
      expect { list(**bad) }.to raise_error(Ghostnode::SiteEvents::BadRequest), bad.inspect
    end
  end

  it 'answers the signed call on /siteapi and delivers nothing to other servers or people' do
    status = make
    viewer
    raw, sig, kid = site_request('peer.list', { 'viewer' => '43', 'subs' => ['42'], 'before' => '', 'limit' => 5 })
    expect do
      code, body, = Ghostnode::SiteApi.receive(raw, sig, kid)
      expect(code).to eq 200
      expect(JSON.parse(body)['items'].pluck('id')).to eq [status.id.to_s]
    end.to_not change(Notification, :count)
    expect(ActivityPub::DeliveryWorker.jobs).to be_empty
  end
end
