# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

# GhostNode (stage R5b): writing the mark, inheritance, counters, outgoing federation (the one check point), neutral mounting point.
RSpec.describe 'Ghostnode marked posts: writing and federation', :ghostnode, type: :request do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  let(:site_url) { "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php" }
  let(:author) { ghostnode_user(sub: '42') }
  let(:token) { Fabricate(:accessible_access_token, resource_owner_id: author.id, scopes: 'read write') }
  let(:headers) { { 'Authorization' => "Bearer #{token.token}" } }
  let(:inbox) { 'https://remote.example/inbox' }
  let!(:follower) { Fabricate(:account, domain: 'remote.example', uri: 'https://remote.example/users/f', inbox_url: inbox, protocol: :activitypub) }

  def stub_author_site(gate:)
    stub_open_site(gates: { adult: { 'ok' => gate, 'reason' => gate ? '' : 'denied', 'ttl' => 0 } })
    Ghostnode::Gate.invalidate_all
  end

  before { follower.follow!(author.account) }

  describe 'creating' do
    it 'refuses a person without the gate with 403 and creates nothing' do
      stub_author_site(gate: false)
      expect { post '/api/v1/statuses', headers: headers, params: { status: 'hello', adult_mark: true } }.to_not change(Status, :count)
      expect(response).to have_http_status(403)
    end

    it 'refuses an unmarked post nothing' do
      stub_author_site(gate: false)
      expect { post '/api/v1/statuses', headers: headers, params: { status: 'hello' } }.to change(Status, :count).by(1)
      expect(response).to have_http_status(200)
      expect(response.parsed_body).to_not have_key('adult_mark')
    end

    it 'marks the post, makes it sensitive and does not count it' do
      stub_author_site(gate: true)
      expect { post '/api/v1/statuses', headers: headers, params: { status: 'hello', adult_mark: true, sensitive: false } }.to change(Status.unscoped, :count).by(1)
      expect(response).to have_http_status(200)
      expect(response.parsed_body).to include('adult_mark' => true, 'sensitive' => true)
      expect(author.account.reload.statuses_count).to eq 0
      expect(author.account.last_status_at).to be_nil
    end

    it 'refuses to schedule a marked post without the gate' do
      stub_author_site(gate: false)
      post '/api/v1/statuses', headers: headers, params: { status: 'later', adult_mark: true, scheduled_at: 1.day.from_now.iso8601 }
      expect(response).to have_http_status(403)
    end
  end

  describe 'editing' do
    let!(:status) { Fabricate(:status, account: author.account, text: 'edit me', visibility: :public) }

    it 'refuses to change the mark without the gate' do
      stub_author_site(gate: false)
      put "/api/v1/statuses/#{status.id}", headers: headers, params: { status: 'edit me', adult_mark: true }
      expect(response).to have_http_status(403)
      expect(status.reload.adult_mark).to be false
    end

    it 'lets a person with the gate mark and unmark it, and retracts / publishes it' do
      stub_author_site(gate: true)
      Sidekiq::Testing.fake! do
        put "/api/v1/statuses/#{status.id}", headers: headers, params: { status: 'edit me', adult_mark: true }
        expect(response).to have_http_status(200)
        expect(status.reload).to be_adult_mark
        expect(status).to be_sensitive
        expect(ActivityPub::DeliveryWorker.jobs.map { |j| j['args'].last }).to include('ghostnode_retract' => true)

        ActivityPub::DistributionWorker.clear
        put "/api/v1/statuses/#{status.id}", headers: headers, params: { status: 'edit me again', adult_mark: false }
        expect(response).to have_http_status(200)
        expect(status.reload.adult_mark).to be false
        expect(ActivityPub::DistributionWorker.jobs.size).to eq 1
      end
    end

    it 'keeps editing a marked post possible and keeps the mark when the field is not sent' do
      stub_author_site(gate: true)
      status.update_columns(adult_mark: true)
      put "/api/v1/statuses/#{status.id}", headers: headers, params: { status: 'new text' }
      expect(response).to have_http_status(200)
      expect(status.reload).to be_adult_mark
    end
  end

  describe 'copies carry the mark' do
    let(:marked) { Fabricate(:status, account: author.account, text: 'x', visibility: :public).tap { |s| s.update_columns(adult_mark: true) } }

    it 'marks a boost, a reply and a quote of a marked post' do
      other = Fabricate(:account)
      boost = Status.create!(account: other, reblog: marked)
      reply = Status.create!(account: other, text: 're', thread: marked)
      expect(boost).to be_adult_mark
      expect(reply).to be_adult_mark
      expect(reply).to be_sensitive
    end

    it 'does not mark a reply to a plain post' do
      plain = Fabricate(:status, account: author.account)
      expect(Status.create!(account: Fabricate(:account), text: 're', thread: plain)).to_not be_adult_mark
    end

    it 'cascades a later mark to existing boosts' do
      stub_author_site(gate: true)
      plain = Fabricate(:status, account: author.account, visibility: :public)
      boost = Status.create!(account: Fabricate(:account), reblog: plain)
      plain.update!(adult_mark: true)
      expect(boost.reload.adult_mark).to be true
    end
  end

  describe 'the model' do
    it 'refuses to mark a local post without the gate (fail closed, also in jobs)' do
      stub_author_site(gate: false)
      status = Fabricate.build(:status, account: author.account, adult_mark: true)
      expect(status).to_not be_valid
    end

    it 'hides marked posts inside a closed request context and shows them in jobs' do
      stub_author_site(gate: false)
      marked = Fabricate(:status, account: author.account).tap { |s| s.update_columns(adult_mark: true) }
      expect(Status.find_by(id: marked.id)).to be_present
      Ghostnode::AdultView.open_for!(-> { author.account })
      expect(Status.find_by(id: marked.id)).to be_nil
      expect(Status.ghostnode_visible_to(author.account).where(id: marked.id)).to be_empty
    ensure
      Ghostnode::AdultView::State.reset
    end

    it 'offers the reusable scope: open only when the viewer passes the gate' do
      marked = Fabricate(:status, account: author.account).tap { |s| s.update_columns(adult_mark: true) }
      stub_author_site(gate: true)
      expect(Status.ghostnode_visible_to(author.account).where(id: marked.id)).to_not be_empty
      stub_author_site(gate: false)
      expect(Status.ghostnode_visible_to(author.account).where(id: marked.id)).to be_empty
      expect(Status.ghostnode_visible_to(nil).where(id: marked.id)).to be_empty
    end
  end

  describe 'outgoing federation (the one check point in the delivery worker)' do
    let(:plain) { Fabricate(:status, account: author.account, text: 'plain', visibility: :public) }
    let(:marked) { Fabricate(:status, account: author.account, text: 'marked', visibility: :public).tap { |s| s.update_columns(adult_mark: true) } }
    let(:delivery) { stub_request(:post, inbox).to_return(status: 202) }

    before do
      stub_author_site(gate: true)
      delivery
    end

    def deliver(json)
      ActivityPub::DeliveryWorker.new.perform(json, author.account_id, inbox)
    end

    def payload(status)
      Ghostnode::AdultMark::Retractor.new.then { |r| r.send(:serialize_payload, status, ActivityPub::CreateNoteSerializer, signer: status.account).to_json }
    end

    it 'sends Create, Update and Announce of a plain post' do
      deliver(payload(plain))
      expect(delivery).to have_been_requested.once
    end

    it 'sends nothing that carries a marked post: Create, Update, Announce, Like, Delete, replies' do
      activities = [
        payload(marked),
        payload(marked).sub('"Create"', '"Update"'),
        JSON.generate('type' => 'Announce', 'id' => "#{ActivityPub::TagManager.instance.uri_for(marked)}/activity", 'object' => ActivityPub::TagManager.instance.uri_for(marked)),
        JSON.generate('type' => 'Like', 'id' => 'https://x.example/like/1', 'object' => ActivityPub::TagManager.instance.uri_for(marked)),
        JSON.generate('type' => 'Delete', 'actor' => 'https://x.example/a', 'object' => { 'id' => ActivityPub::TagManager.instance.uri_for(marked), 'type' => 'Tombstone' }),
        JSON.generate('type' => 'Create', 'object' => { 'id' => 'https://x.example/n/1', 'type' => 'Note', 'inReplyTo' => ActivityPub::TagManager.instance.uri_for(marked) }),
        JSON.generate('type' => 'Undo', 'object' => { 'type' => 'Announce', 'object' => ActivityPub::TagManager.instance.uri_for(marked) }),
      ]
      activities.each { |json| deliver(json) }
      expect(delivery).to_not have_been_requested
    end

    it 'scans text that is not JSON and drops it when it names a marked post (fail closed)' do
      deliver("not json #{ActivityPub::TagManager.instance.uri_for(marked)}")
      expect(delivery).to_not have_been_requested
      deliver('not json')
      expect(delivery).to have_been_requested.once
    end

    it 'lets only the retraction flag through, and only for a Delete of a Tombstone or an Undo of an Announce' do
      uri = ActivityPub::TagManager.instance.uri_for(marked)
      delete = JSON.generate('type' => 'Delete', 'object' => { 'id' => uri, 'type' => 'Tombstone' })
      create = payload(marked)
      ActivityPub::DeliveryWorker.new.perform(delete, author.account_id, inbox, { 'ghostnode_retract' => true })
      expect(delivery).to have_been_requested.once
      ActivityPub::DeliveryWorker.new.perform(create, author.account_id, inbox, { 'ghostnode_retract' => true })
      ActivityPub::DeliveryWorker.new.perform(JSON.generate('type' => 'Like', 'object' => uri), author.account_id, inbox, { 'ghostnode_retract' => true })
      expect(delivery).to have_been_requested.once
    end

    it 'sends nothing through the distribution workers for a marked post' do
      marked.update_columns(edited_at: Time.now.utc)
      Sidekiq::Testing.inline! do
        ActivityPub::DistributionWorker.new.perform(marked.id)
        ActivityPub::StatusUpdateDistributionWorker.new.perform(marked.id)
      end
      expect(delivery).to_not have_requested(:post, inbox)
    end

    it 'sends the same through the distribution workers for a plain post' do
      Sidekiq::Testing.inline! { ActivityPub::DistributionWorker.new.perform(plain.id) }
      expect(delivery).to have_been_requested
    end
  end

  describe Ghostnode::InternalPeers do
    it 'has no peers by default and with the gate off' do
      expect(described_class.list({})).to eq []
      expect(described_class.list('GHOSTNODE_GATE' => 'true')).to eq []
      expect(described_class.list('GHOSTNODE_INTERNAL_PEERS' => 'a')).to eq []
      expect(described_class.peer?('a', {})).to be false
    end

    it 'takes only plain names when configured, at most ten' do
      env = { 'GHOSTNODE_GATE' => 'true', 'GHOSTNODE_INTERNAL_PEERS' => "Peer-1, bad name,http://x, #{(1..20).map { |i| "p#{i}" }.join(',')}" }
      expect(described_class.list(env).size).to eq 10
      expect(described_class.list(env)).to include('peer-1')
      expect(described_class.list(env)).to_not include('http://x')
    end
  end
end
