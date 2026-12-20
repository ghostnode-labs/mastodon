# frozen_string_literal: true

require 'rails_helper'

# GhostNode fork: backfill of remote accounts' older posts.
RSpec.describe Ghostnode::BackfillAccountService do
  subject { described_class.new }

  let(:domain) { 'remote.example' }
  let(:account) do
    Fabricate(:account, domain: domain, username: 'bob', protocol: :activitypub, uri: "https://#{domain}/users/bob",
                        outbox_url: "https://#{domain}/users/bob/outbox", inbox_url: "https://#{domain}/users/bob/inbox")
  end
  let(:ap_json) { { 'content-type' => 'application/activity+json' } }
  let(:public_to) { ['https://www.w3.org/ns/activitystreams#Public'] }

  def note(index, extra = {})
    {
      'id' => "https://#{domain}/users/bob/statuses/#{index}",
      'type' => 'Note',
      'attributedTo' => account.uri,
      'content' => "post #{index}",
      'published' => (Time.now.utc - 2.days - index.minutes).iso8601,
      'to' => public_to,
      'cc' => [],
    }.merge(extra)
  end

  def create_activity(object, extra = {})
    {
      'id' => "#{object['id']}/activity",
      'type' => 'Create',
      'actor' => account.uri,
      'published' => object['published'],
      'to' => object['to'],
      'cc' => object['cc'],
      'object' => object,
    }.merge(extra)
  end

  def stub_json(url, body)
    stub_request(:get, url).to_return(status: 200, body: body.to_json, headers: ap_json)
  end

  def stub_outbox(pages)
    stub_json(account.outbox_url, { '@context' => 'https://www.w3.org/ns/activitystreams', 'id' => account.outbox_url, 'type' => 'OrderedCollection', 'first' => "#{account.outbox_url}?page=1" })
    pages.each_with_index do |items, i|
      page = { '@context' => 'https://www.w3.org/ns/activitystreams', 'id' => "#{account.outbox_url}?page=#{i + 1}", 'type' => 'OrderedCollectionPage', 'orderedItems' => items }
      page['next'] = "#{account.outbox_url}?page=#{i + 2}" if i < pages.size - 1
      stub_json("#{account.outbox_url}?page=#{i + 1}", page)
    end
  end

  before do
    Setting.ghostnode_backfill_enabled = true
    stub_request(:get, %r{\Ahttps://remote\.example/watch}).to_return(status: 404)
  end

  it 'imports the posts of the first page' do
    stub_outbox([(1..3).map { |i| create_activity(note(i)) }])

    expect { subject.call(account, limit: 10) }.to change { Status.where(account: account).count }.by(3)
  end

  # GhostNode R2 (plan 5a.3): outgoing GETs are signed with the instance actor, never with the key of a local follower
  it 'signs its fetches with the instance actor even when a local user follows the account' do
    follower = Fabricate(:account)
    follower.follow!(account)
    stub_outbox([[create_activity(note(1))]])
    signers = []
    allow(Request).to receive(:new).and_wrap_original do |original, *args, **kwargs|
      original.call(*args, **kwargs).tap do |request|
        allow(request).to receive(:on_behalf_of).and_wrap_original do |inner, actor, **opts|
          signers << actor
          inner.call(actor, **opts)
        end
      end
    end

    subject.call(account, limit: 10)

    expect(signers).to_not be_empty
    expect(signers.uniq).to eq [Account.representative]
  end

  it 'stops at the limit' do
    stub_outbox([(1..5).map { |i| create_activity(note(i)) }])

    expect(subject.call(account, limit: 2)).to eq 2
    expect(Status.where(account: account).count).to eq 2
  end

  it 'walks at most three pages' do
    pages = (0..3).map { |p| (1..2).map { |i| create_activity(note((p * 10) + i)) } }
    stub_outbox(pages)

    subject.call(account, limit: 100)

    expect(Status.where(account: account).count).to eq 6
    expect(a_request(:get, "#{account.outbox_url}?page=4")).to_not have_been_made
  end

  it 'stops paginating once enough items are collected' do
    pages = (0..2).map { |p| (1..3).map { |i| create_activity(note((p * 10) + i)) } }
    stub_outbox(pages)

    subject.call(account, limit: 3)

    expect(a_request(:get, "#{account.outbox_url}?page=2")).to_not have_been_made
  end

  it 'skips statuses that are already known' do
    Fabricate(:status, account: account, uri: note(1)['id'], text: 'known')
    stub_outbox([[create_activity(note(1)), create_activity(note(2))]])

    expect(subject.call(account, limit: 10)).to eq 1
    expect(Status.find_by(uri: note(1)['id']).text).to eq 'known'
  end

  it 'ignores activities that are not Create' do
    announce = { 'id' => "https://#{domain}/announce/1", 'type' => 'Announce', 'actor' => account.uri, 'object' => 'https://other.example/posts/1', 'published' => 3.days.ago.iso8601, 'to' => public_to }
    stub_outbox([[announce, create_activity(note(1))]])

    expect(subject.call(account, limit: 10)).to eq 1
    expect(a_request(:get, 'https://other.example/posts/1')).to_not have_been_made
  end

  it 'ignores posts that are not public' do
    stub_outbox([[create_activity(note(1, 'to' => ["https://#{domain}/users/bob/followers"]))]])

    expect(subject.call(account, limit: 10)).to eq 0
  end

  it 'ignores inline objects attributed to someone else' do
    stub_outbox([[create_activity(note(1, 'attributedTo' => "https://#{domain}/users/mallory"))]])
    stub_request(:get, note(1)['id']).to_return(status: 404)

    expect(subject.call(account, limit: 10)).to eq 0
  end

  it 'fetches objects given only as a URI' do
    object = note(1)
    stub_outbox([[create_activity(object).merge('object' => object['id'])]])
    stub_json(object['id'], object.merge('@context' => 'https://www.w3.org/ns/activitystreams'))

    expect(subject.call(account, limit: 10)).to eq 1
  end

  it 'does nothing for blocked domains' do
    Fabricate(:domain_block, domain: domain, severity: :suspend)
    stub_outbox([[create_activity(note(1))]])

    expect(subject.call(account, limit: 10)).to eq 0
    expect(a_request(:get, account.outbox_url)).to_not have_been_made
  end

  it 'does nothing for local accounts' do
    expect(subject.call(Fabricate(:account), limit: 10)).to eq 0
  end

  it 'does nothing for suspended accounts' do
    account.update!(suspended_at: Time.now.utc)

    expect(subject.call(account, limit: 10)).to eq 0
  end

  it 'creates no notifications and no feed distribution, even if a local user is mentioned' do
    local = Fabricate(:account, username: 'alice')
    Fabricate(:follow, account: local, target_account: account)
    mention = { 'type' => 'Mention', 'href' => ActivityPub::TagManager.instance.uri_for(local), 'name' => '@alice' }
    stub_outbox([[create_activity(note(1, 'tag' => [mention])), create_activity(note(2, 'published' => 1.hour.ago.iso8601))]])

    Sidekiq::Worker.clear_all
    subject.call(account, limit: 10)

    expect(Notification.count).to eq 0
    expect(DistributionWorker.jobs).to be_empty
    expect(Status.where(account: account).pluck(:uri)).to eq [note(1)['id']]
  end

  it 'skips posts inside the realtime window' do
    stub_outbox([[create_activity(note(1, 'published' => 1.hour.ago.iso8601))]])

    expect(subject.call(account, limit: 10)).to eq 0
  end
end
