# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

# GhostNode: nobody decides about themselves (Ghostnode::OwnCase). WebMock only, no real account.
RSpec.describe Ghostnode::OwnCase, :ghostnode, type: :request do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  after { FileUtils.rm_rf(Rails.root.join('tmp', 'ghostnode_private_media')) }

  before do
    stub_website(website)
    allow(Ghostnode::Gate).to receive(:login_method_for).and_return('oidc')
    report
  end

  let(:website) { { 'level' => 'admin', 'perms' => %w(social.access social.moderate) } }
  let(:admin_role) { Ghostnode::Roles.role_for('admin') }
  let(:reported) { give_role(ghostnode_user(sub: '61'), admin_role) }
  let(:other) { give_role(ghostnode_user(sub: '62'), admin_role) }
  let!(:status) do
    status = Fabricate(:status, account: reported.account, text: 'x')
    status.update_columns(adult_mark: true, sensitive: true)
    status
  end
  let!(:report) do
    Sidekiq::Testing.inline! { Ghostnode::MinorHold.hold!(status) }
    Report.find_by!(target_account: reported.account)
  end

  # like stub_open_site, plus the answer to report.adult
  def stub_website(user)
    stub_site do |act, _body|
      case act
      when 'gate.check' then { 'ok' => true, 'reason' => '', 'ttl' => 15 }
      when 'state.get' then { 'ok' => true, 'maintenance' => false, 'panic' => false, 'adult_off' => false, 'version' => 1 }
      when 'user.get' then { 'ok' => true, 'found' => true, 'active' => true, 'banned' => false, 'deleted' => false, 'username' => 'u', 'roles' => [], 'twofa_ok' => true }.merge(user)
      else { 'ok' => true, 'id' => 1 }
      end
    end
  end

  def held = Status.unscoped.find_by(id: status.id)

  def api(user) = { 'Authorization' => "Bearer #{Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: 'read write admin:read admin:write').token}" }

  def expect_unknown(method, path, own_path, **)
    send(method, path, **)
    unknown = response.status
    send(method, own_path, **)
    expect([response.status, unknown]).to eq [404, 404]
  end

  context 'with the reported person holding moderation rights' do
    before { sign_in reported }

    it 'does not find the report about themselves: page, list and every action' do
      get '/admin/reports'
      expect(response.body).to_not include("/admin/reports/#{report.id}")
      expect_unknown(:get, '/admin/reports/999999', "/admin/reports/#{report.id}")
      %w(assign_to_self unassign resolve reopen).each { |action| expect_unknown(:post, "/admin/reports/999999/#{action}", "/admin/reports/#{report.id}/#{action}") }
      post '/admin/report_notes', params: { report_note: { report_id: report.id, content: 'x' }, create_and_resolve: '1' }
      expect(response).to have_http_status(404)
      post "/admin/accounts/#{reported.account_id}/action", params: { admin_account_action: { report_id: report.id, type: 'delete' } }
      expect(response).to have_http_status(404)
      expect(report.reload.action_taken?).to be false
      expect(report.assigned_account_id).to be_nil
    end

    it 'can neither release nor delete the own held post, by any way' do
      post "/admin/held_posts/#{status.id}/release"
      expect(response).to have_http_status(404)
      delete "/admin/held_posts/#{status.id}"
      expect(response).to have_http_status(404)
      post "/admin/accounts/#{reported.account_id}/statuses/batch", params: { admin_status_batch_action: { status_ids: [status.id] }, report_id: report.id, remove_from_report: '1' }
      expect(response).to have_http_status(404)
      expect { Ghostnode::MinorHold.release!(held, by: reported) }.to raise_error(Ghostnode::MinorHold::NotAllowed)
      expect { Ghostnode::MinorHold.delete!(held, by: reported) }.to raise_error(Ghostnode::MinorHold::NotAllowed)
      expect(Admin::StatusPolicy.new(reported.account, held).destroy?).to be false
      expect(ReportPolicy.new(reported.account, report).update?).to be false
      expect(held.deleted_at).to be_present
      expect(report.reload.status_ids).to eq [status.id]
    end

    it 'can not approve an own appeal' do
      strike = Fabricate(:account_warning, target_account: reported.account, action: :delete_statuses, status_ids: [status.id])
      appeal = Fabricate(:appeal, account: reported.account, strike: strike)
      expect_unknown(:post, '/admin/disputes/appeals/999999/approve', "/admin/disputes/appeals/#{appeal.id}/approve")
      expect(appeal.reload.approved_at).to be_nil
    end
  end

  it 'is the same over the admin API' do
    headers = api(reported)
    get '/api/v1/admin/reports', headers: headers
    expect(response.parsed_body.pluck('id')).to_not include(report.id.to_s)
    expect_unknown(:get, '/api/v1/admin/reports/999999', "/api/v1/admin/reports/#{report.id}", headers: headers)
    %w(resolve assign_to_self unassign reopen).each { |action| expect_unknown(:post, "/api/v1/admin/reports/999999/#{action}", "/api/v1/admin/reports/#{report.id}/#{action}", headers: headers) }
    expect_unknown(:put, '/api/v1/admin/reports/999999', "/api/v1/admin/reports/#{report.id}", headers: headers, params: { category: 'spam' })
    post "/api/v1/admin/accounts/#{reported.account_id}/action", headers: headers, params: { type: 'none', report_id: report.id }
    expect(response).to have_http_status(404)
    expect(report.reload.action_taken?).to be false
    expect(report.category).to eq 'legal'
  end

  it 'leaves other moderators able to decide' do
    sign_in other
    get "/admin/reports/#{report.id}"
    expect(response.body).to include("/admin/held_posts/#{status.id}")
    post "/admin/held_posts/#{status.id}/release"
    expect(held.deleted_at).to be_nil
  end

  it 'exempts the owner and RootAdmins' do
    stub_website(website.merge('root' => true))
    sign_in reported
    get "/admin/reports/#{report.id}"
    expect(response).to have_http_status(200)
    post "/admin/held_posts/#{status.id}/release"
    expect(held.deleted_at).to be_nil
  end

  it 'does not notify the reported person about the report on themselves' do
    other
    expect(described_class.recipients(reported.account_id).map(&:id)).to include(other.id)
    expect(described_class.recipients(reported.account_id).map(&:id)).to_not include(reported.id)
  end

  it 'sends the GhostID of the reported person with report.adult, and copes with an older website' do
    sent = []
    old = false
    stub_site do |act, body|
      next { 'ok' => true } unless act == 'report.adult'

      sent << body.slice('rid', 'sub', 'urg')
      old && body.key?('sub') ? [400, { 'ok' => false, 'error' => 'bad_payload' }] : { 'ok' => true }
    end
    Ghostnode::AdultReportWorker.new.perform(report.id)
    expect(sent.last).to include('rid' => report.id, 'sub' => '61', 'urg' => 1)
    old = true
    expect(Ghostnode::AdultReportWorker.new.perform(report.id)).to be true
    expect(sent.last).to eq('rid' => report.id, 'urg' => 1)
  end

  context 'with further matters of one\'s own' do
    before { sign_in reported }

    it 'does not lift measures against the own account or write notes about oneself' do
      reported.account.sensitize!
      post "/admin/accounts/#{reported.account_id}/unsensitive"
      expect(response).to have_http_status(403)
      expect(reported.account.reload.sensitized?).to be true
      post '/admin/account_moderation_notes', params: { account_moderation_note: { target_account_id: reported.account_id, content: 'x' } }
      expect(response).to have_http_status(404)
    end

    it 'does not run collection actions on the own account' do
      post "/admin/accounts/#{reported.account_id}/collections/batch", params: { admin_collection_batch_action: { collection_ids: [1] }, report: '1' }
      expect(response).to have_http_status(404)
    end

    it 'knows the other GhostIDs of the same person' do
      stub_website(website.merge('ids' => %w(61 62)))
      expect(described_class.about?(reported.account_id, other)).to be true
    end
  end

  context 'with a report of the website' do
    let(:plain) { Fabricate(:status, account: ghostnode_user(sub: '63').account, text: 'y') }
    let(:web_report) do
      Ghostnode::PeerReport.report('id' => plain.id.to_s, 'hide' => true, 'urgent' => true, 'by' => ['62'])
      Report.find_by!(target_account: plain.account)
    end

    it 'keeps the one who reported it out of the case' do
      web_report
      sign_in other
      get "/admin/reports/#{web_report.id}"
      expect(response).to have_http_status(404)
      delete "/admin/held_posts/#{plain.id}"
      expect(response).to have_http_status(404)
    end

    it 'is only removed on the decision of the website' do
      web_report
      sign_in reported
      delete "/admin/held_posts/#{plain.id}"
      expect(response).to have_http_status(403)
      post "/admin/accounts/#{plain.account_id}/action", params: { admin_account_action: { report_id: web_report.id, type: 'delete' } }
      expect(response).to have_http_status(403)
      expect(Status.unscoped.find_by(id: plain.id)).to be_present
      expect(web_report.reload.action_taken?).to be false
    end
  end

  context 'with a post the website marked' do
    let(:author) { ghostnode_user(sub: '63') }
    let(:plain) { Fabricate(:status, account: author.account, text: 'y') }

    before { Sidekiq::Testing.inline! { Ghostnode::PeerReport.report('id' => plain.id.to_s, 'hide' => true, 'urgent' => true, 'by' => ['62']) } }

    def web_report = Report.find_by!(target_account: author.account)

    it 'stays locked after the report is resolved: no release, no removal, no clean-up' do
      web_report.resolve!(other.account)
      sign_in reported
      post "/admin/held_posts/#{plain.id}/release"
      expect(response).to have_http_status(403)
      delete "/admin/held_posts/#{plain.id}"
      expect(response).to have_http_status(403)
      Status.unscoped.where(id: plain.id).update_all(deleted_at: 40.days.ago)
      Scheduler::UserCleanupScheduler.new.send(:clean_discarded_statuses!)
      expect(Status.unscoped.find_by(id: plain.id)).to be_present
    end

    it 'survives the deletion of the account' do
      web_report.resolve!(other.account)
      Sidekiq::Testing.inline! { DeleteAccountService.new.call(author.account, reserve_email: false) }
      expect(Status.unscoped.find_by(id: plain.id)).to be_present
    end

    it 'is free again once the website releases it' do
      Ghostnode::PeerReport.release('id' => plain.id.to_s)
      expect(Ghostnode::MinorHold.locked?([plain.id], reported)).to be false
    end

    it 'locks even the owner while the authorities are involved' do
      stub_website(website.merge('root' => true))
      Ghostnode::Gate.invalidate_user('61')
      expect(Ghostnode::MinorHold.locked?([plain.id], reported)).to be false
      Ghostnode::PeerReport.authority('id' => plain.id.to_s, 'on' => true)
      expect(Ghostnode::MinorHold.locked?([plain.id], reported)).to be true
      Ghostnode::PeerReport.authority('id' => plain.id.to_s, 'on' => false)
      expect(Ghostnode::MinorHold.locked?([plain.id], reported)).to be false
    end

    it 'forgets who reported after a time and with the account' do
      key = described_class.reporter_key('62')
      expect(RedisConnection.with { |redis| redis.ttl(key) }).to be_positive
      Sidekiq::Testing.inline! { DeleteAccountService.new.call(other.account, reserve_email: false) }
      expect(RedisConnection.with { |redis| redis.exists?(key) }).to be false
    end

    it 'keeps the mark in the database, not only in the cache' do
      expect(Ghostnode::SiteLock.find_by(status_id: plain.id)).to have_attributes(minor: true)
      RedisConnection.with(&:flushdb)
      expect(Ghostnode::MinorHold.site_ids).to include(plain.id)
    end

    it 'marks only a suspected minor, also when the website does not hide' do
      other_post = Fabricate(:status, account: author.account, text: 'z')
      Ghostnode::PeerReport.report('id' => other_post.id.to_s, 'hide' => false, 'urgent' => true, 'minor' => false)
      expect(Ghostnode::MinorHold.site_ids).to_not include(other_post.id)
      Ghostnode::PeerReport.report('id' => other_post.id.to_s, 'hide' => false, 'urgent' => true, 'minor' => true)
      expect(Ghostnode::MinorHold.site_ids).to include(other_post.id)
    end
  end
end
