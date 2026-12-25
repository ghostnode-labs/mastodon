# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

# GhostNode: the signed calls "peer.report" and "peer.drop" of the website. WebMock only, no real account.
RSpec.describe Ghostnode::PeerReport, :ghostnode do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  after { FileUtils.rm_rf(Rails.root.join('tmp', 'ghostnode_private_media')) }

  let(:author) { ghostnode_user(sub: '42') }
  let(:redis) { Redis.new }
  let!(:media) { Fabricate(:media_attachment, account: author.account) }
  let!(:status) do
    status = Fabricate(:status, account: author.account, text: 'x')
    status.update_columns(adult_mark: true, sensitive: true)
    media.update!(status_id: status.id)
    Ghostnode::PrivateMedia.sync_status(status)
    status
  end

  before do
    stub_site do |act, _body|
      case act
      when 'gate.check' then { 'ok' => true, 'reason' => '', 'ttl' => 15 }
      when 'state.get' then { 'ok' => true, 'maintenance' => false, 'panic' => false, 'adult_off' => false, 'version' => 1 }
      else { 'ok' => true, 'id' => 1 }
      end
    end
  end

  def reports = Report.where('? = ANY (status_ids)', status.id)
  def stored = Status.unscoped.find_by(id: status.id)

  it 'files a report without hiding, with a proof but no content' do
    answer = described_class.report('id' => status.id.to_s, 'hide' => false)
    expect(answer).to include('found' => true, 'sub' => '42', 'at' => status.created_at.to_i)
    proof = answer['files'].first
    expect(proof['sha256']).to eq Digest::SHA256.file(media.reload.file.path(:original)).hexdigest
    expect(proof['size']).to be > 0
    expect(answer.to_s).to_not include('private_media')
    expect(reports.unresolved.size).to eq 1
    expect(stored.deleted_at).to be_nil
    described_class.report('id' => status.id.to_s, 'hide' => false)
    expect(reports.count).to eq 1
  end

  it 'hides through the existing hold, and the post survives the author deleting it' do
    Sidekiq::Testing.inline! { described_class.report('id' => status.id.to_s, 'hide' => true) }
    expect(stored.deleted_at).to be_present
    expect(reports.unresolved.size).to eq 1
    expect(Ghostnode::MinorHold.held_ids).to include(status.id)
  end

  it 'keeps a reported post when its author deletes it' do
    described_class.report('id' => status.id.to_s, 'hide' => false)
    expect(Status.find(status.id).reported?).to be true
  end

  it 'drops only a post held by such a report, files included' do
    expect(described_class.drop('id' => status.id.to_s)).to eq('dropped' => false)
    described_class.report('id' => status.id.to_s, 'hide' => false)
    expect(described_class.drop('id' => status.id.to_s)).to eq('dropped' => false)
    Sidekiq::Testing.inline! { described_class.report('id' => status.id.to_s, 'hide' => true) }
    path = media.reload.file.path(:original)
    expect(Sidekiq::Testing.inline! { described_class.drop('id' => status.id.to_s) }).to eq('dropped' => true)
    expect(stored).to be_nil
    expect(File.file?(path)).to be false
    expect(reports.unresolved.size).to eq 0
    expect(described_class.drop('id' => status.id.to_s)).to eq('dropped' => true)
  end

  it 'touches no unmarked or foreign post and refuses bad arguments' do
    status.update_columns(adult_mark: false)
    expect(described_class.report('id' => status.id.to_s, 'hide' => true)).to eq('found' => false)
    status.update_columns(adult_mark: true, local: false)
    expect(described_class.report('id' => status.id.to_s, 'hide' => true)).to eq('found' => false)
    expect { described_class.report('id' => 'x', 'hide' => true) }.to raise_error(Ghostnode::SiteEvents::BadRequest)
    expect { described_class.report('id' => '1', 'hide' => 'yes') }.to raise_error(Ghostnode::SiteEvents::BadRequest)
  end

  it 'is reachable only through the signed call' do
    raw, sig, kid = site_request('peer.report', { 'id' => status.id.to_s, 'hide' => false })
    code, body, = Ghostnode::SiteApi.receive(raw, sig, kid)
    expect(code).to eq 200
    expect(JSON.parse(body)['found']).to be true
  end
end
