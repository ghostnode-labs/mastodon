# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

# GhostNode (stage R5c): media files of marked posts lie outside public/ and are delivered only through the gate. WebMock only
# (a fake website), no real account. The delivery answers X-Accel-Redirect (the web server sends the file).
RSpec.describe 'Ghostnode marked posts: media files', :ghostnode, type: :request do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  let(:author) { ghostnode_user(sub: '42') }
  let(:viewer) { ghostnode_user(sub: '43') }
  let(:author_headers) { { 'Authorization' => "Bearer #{Fabricate(:accessible_access_token, resource_owner_id: author.id, scopes: 'read write').token}" } }
  let(:viewer_headers) { { 'Authorization' => "Bearer #{Fabricate(:accessible_access_token, resource_owner_id: viewer.id, scopes: 'read write').token}" } }
  let(:media) { Fabricate(:media_attachment, account: author.account) }
  let(:private_root) { Ghostnode::PrivateMedia.root }

  def stub_gate(adult_subs: %w(42 43), panic: false)
    stub_site do |act, body|
      case act
      when 'gate.check'
        ok = body['area'] == 'adult' ? adult_subs.include?(body['sub']) : true
        { 'ok' => ok, 'reason' => ok ? '' : 'denied', 'ttl' => 0 }
      when 'state.get' then { 'ok' => true, 'maintenance' => false, 'panic' => panic, 'adult_off' => panic, 'version' => 1 }
      when 'user.get' then { 'ok' => true, 'found' => true, 'active' => true, 'banned' => false, 'deleted' => false, 'username' => 'u', 'roles' => [], 'perms' => [], 'twofa_ok' => true }
      when 'audit.write' then { 'ok' => true, 'id' => 1 }
      else { 'ok' => false, 'error' => 'unknown_act' }
      end
    end
    Ghostnode::Gate.invalidate_all
  end

  def public_files(record)
    Ghostnode::PrivateMedia.paths(record).select { |path| File.file?(path) }
  end

  def post_marked
    post '/api/v1/statuses', headers: author_headers, params: { status: 'with picture', media_ids: [media.id.to_s], gn_flag_k: true, visibility: 'public' }
    expect(response).to have_http_status(200)
    Status.unscoped.find(response.parsed_body['id'])
  end

  def signed_path(record = media, viewer_account = viewer.account, kind: 'f', style: 'original', now: Time.now.to_i)
    Ghostnode::PrivateMedia.path(record, kind, style, viewer_account, now: now)
  end

  after { FileUtils.rm_rf(Rails.root.join('tmp', 'ghostnode_private_media')) }

  before { stub_gate }

  describe 'marking' do
    it 'moves the files out of public/ into the private root and flags the attachment' do
      original = media.file.path(:original)
      expect(File.file?(original)).to be true
      expect(original).to_not start_with(private_root)
      post_marked
      media.reload
      expect(media).to be_ghostnode_private
      expect(File.exist?(original)).to be false
      expect(media.file.path(:original)).to start_with("#{private_root}/")
      expect(File.file?(media.file.path(:original))).to be true
      expect(public_files(media)).to all(start_with(private_root))
      expect(media.file.path(:original)).to_not start_with(Rails.public_path.to_s)
    end

    it 'moves the files back when the post is unmarked' do
      status = post_marked
      private_path = media.reload.file.path(:original)
      put "/api/v1/statuses/#{status.id}", headers: author_headers, params: { status: 'with picture', media_ids: [media.id.to_s], gn_flag_k: false }
      expect(response).to have_http_status(200)
      media.reload
      expect(media).to_not be_ghostnode_private
      expect(File.exist?(private_path)).to be false
      expect(File.file?(media.file.path(:original))).to be true
      expect(media.file.path(:original)).to_not start_with(private_root)
    end

    it 'fails closed (422, nothing marked) when no private storage is available' do
      allow(Ghostnode::PrivateMedia).to receive(:available?).and_return(false)
      expect { post '/api/v1/statuses', headers: author_headers, params: { status: 'x', media_ids: [media.id.to_s], gn_flag_k: true } }.to_not change(Status.unscoped, :count)
      expect(response).to have_http_status(422)
      expect(media.reload).to_not be_ghostnode_private
      expect(File.file?(media.file.path(:original))).to be true
    end

    it 'rolls the copy back when the transaction fails' do
      status = Fabricate(:status, account: author.account, text: 'x')
      media.update_columns(status_id: status.id)
      status.update_columns(adult_mark: true)
      begin
        ActiveRecord::Base.transaction do
          Ghostnode::PrivateMedia.sync_status(status.reload)
          raise ActiveRecord::Rollback
        end
      end
      expect(media.reload).to_not be_ghostnode_private
      expect(File.file?(media.file.path(:original))).to be true
      expect(Dir.glob("#{private_root}/**/*").select { |f| File.file?(f) }).to be_empty
    end

    it 'answers the author with the new address right after posting and after unmarking (review R5c)' do
      post '/api/v1/statuses', headers: author_headers, params: { status: 'x', media_ids: [media.id.to_s], gn_flag_k: true, visibility: 'public' }
      expect(response).to have_http_status(200)
      attachment = response.parsed_body['media_attachments'].first
      expect(attachment['url']).to include('/gn/m/')
      expect(response.body).to_not include('/system/')
      put "/api/v1/statuses/#{response.parsed_body['id']}", headers: author_headers, params: { status: 'y', media_ids: [media.id.to_s], gn_flag_k: false }
      expect(response).to have_http_status(200)
      expect(response.parsed_body['media_attachments'].first['url']).to include('/system/')
      expect(response.body).to_not include('/gn/m/')
    end

    it 'moves the attachments of a deleted marked post back when they are posted again unmarked (redraft, review R5c)' do
      status = post_marked
      Sidekiq::Testing.inline! { delete "/api/v1/statuses/#{status.id}", headers: author_headers }
      expect(media.reload.status_id).to be_nil
      expect(media).to be_ghostnode_private
      post '/api/v1/statuses', headers: author_headers, params: { status: 'again', media_ids: [media.id.to_s], visibility: 'public' }
      expect(response).to have_http_status(200)
      expect(response.parsed_body['media_attachments'].first['url']).to include('/system/')
      media.reload
      expect(media).to_not be_ghostnode_private
      expect(File.file?(media.file.path(:original))).to be true
      expect(media.file.path(:original)).to_not start_with(private_root)
    end

    it 'removes files of a flagged attachment that were left in the public storage (review R5c)' do
      post_marked
      media.reload
      media.ghostnode_private = false
      leftover = media.file.path(:original)
      media.ghostnode_private = true
      FileUtils.mkdir_p(File.dirname(leftover))
      FileUtils.cp(media.file.path(:original), leftover)
      expect(Ghostnode::PrivateMedia.sweep).to eq 1
      expect(File.exist?(leftover)).to be false
      expect(File.file?(media.file.path(:original))).to be true
    end

    it 'sweeps an attachment whose place does not match the mark' do
      status = Fabricate(:status, account: author.account, text: 'x')
      media.update_columns(status_id: status.id)
      status.update_columns(adult_mark: true)
      expect(Ghostnode::PrivateMedia.sweep).to eq 1
      expect(media.reload).to be_ghostnode_private
    end
  end

  describe 'the serializer' do
    it 'gives people behind the gate a short-lived signed address, never the storage path' do
      status = post_marked
      get "/api/v1/statuses/#{status.id}", headers: viewer_headers
      expect(response).to have_http_status(200)
      attachment = response.parsed_body['media_attachments'].first
      expect(attachment['url']).to match(%r{/gn/m/#{media.id}/f/original/\d+/#{viewer.account_id}/[A-Za-z0-9_-]{43}\z})
      expect(attachment['preview_url']).to match(%r{/gn/m/#{media.id}/f/small/})
      expect(response.body).to_not include('/system/')
      expect(response.body).to_not include(private_root)
    end

    it 'renders the edit history with the signed address (review R5c)' do
      status = post_marked
      put "/api/v1/statuses/#{status.id}", headers: author_headers, params: { status: 'edited', media_ids: [media.id.to_s], gn_flag_k: true }
      expect(response).to have_http_status(200)
      get "/api/v1/statuses/#{status.id}/history", headers: viewer_headers
      expect(response).to have_http_status(200)
      urls = response.parsed_body.flat_map { |edit| edit['media_attachments'].pluck('url') }
      expect(urls).to_not be_empty
      expect(urls).to all(include('/gn/m/'))
      expect(response.body).to_not include('/system/')
    end

    it 'gives people without the gate nothing: the post does not exist for them' do
      status = post_marked
      stub_gate(adult_subs: [])
      get "/api/v1/statuses/#{status.id}", headers: viewer_headers
      expect(response).to have_http_status(404)
      get "/api/v1/accounts/#{author.account_id}/statuses", headers: viewer_headers
      expect(response.body).to_not include(media.id.to_s)
      expect(response.body).to_not include('/gn/m/')
    end
  end

  describe 'delivery' do
    before { post_marked }

    it 'answers X-Accel-Redirect with the gate open and sends no body' do
      get signed_path
      expect(response).to have_http_status(200)
      expect(response.headers['X-Accel-Redirect']).to start_with("#{Ghostnode::PrivateMedia.internal_prefix}/media_attachments/files/")
      expect(response.headers['X-Accel-Redirect']).to_not include(private_root)
      expect(response.headers['Content-Type']).to eq 'image/jpeg'
      expect(response.headers['Cache-Control']).to eq 'private, no-store'
      expect(response.headers['X-Content-Type-Options']).to eq 'nosniff'
      expect(response.body).to be_empty
    end

    it 'answers the small preview and the thumbnail kinds only when the file exists' do
      get signed_path(style: 'small')
      expect(response).to have_http_status(404) # the fixture has no generated preview
      small = media.reload.file.path(:small)
      FileUtils.mkdir_p(File.dirname(small))
      FileUtils.cp(media.file.path(:original), small)
      get signed_path(style: 'small')
      expect(response).to have_http_status(200)
      get signed_path(kind: 't')
      expect(response).to have_http_status(404) # no custom thumbnail
    end

    it 'answers 404 without the gate (viewer in the address no longer passes)' do
      stub_gate(adult_subs: ['42'])
      get signed_path
      expect(response).to have_http_status(404)
      expect(response.headers).to_not have_key('X-Accel-Redirect')
    end

    it 'answers 404 during a panic' do
      stub_gate(panic: true)
      get signed_path
      expect(response).to have_http_status(404)
    end

    it 'answers 404 while the website is unreachable' do
      stub_request(:post, "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php").to_timeout
      Ghostnode::Gate.invalidate_all
      get signed_path
      expect(response).to have_http_status(404)
    end

    it 'answers 404 for an expired address and for one signed too far ahead' do
      get signed_path(now: Time.now.to_i - Ghostnode::PrivateMedia::TTL - 5)
      expect(response).to have_http_status(404)
      get signed_path(now: Time.now.to_i + 3_600)
      expect(response).to have_http_status(404)
    end

    it 'answers 404 for a wrong or altered signature, another viewer, another file' do
      path = signed_path
      get path.sub(%r{/[A-Za-z0-9_-]{43}\z}, "/#{'A' * 43}")
      expect(response).to have_http_status(404)
      get path.sub("/#{viewer.account_id}/", "/#{author.account_id}/")
      expect(response).to have_http_status(404)
      get path.sub("/gn/m/#{media.id}/", "/gn/m/#{media.id + 1}/")
      expect(response).to have_http_status(404)
      get path.sub('/original/', '/small/')
      expect(response).to have_http_status(404)
    end

    it 'answers 404 for an attachment that is not flagged (public media is never delivered here)' do
      other = Fabricate(:media_attachment, account: author.account)
      get signed_path(other)
      expect(response).to have_http_status(404)
    end

    it 'does not send the file through the media proxy, not even to a moderator for held media (review R5c)' do
      author.account.suspend!
      stub_site do |act, body|
        case act
        when 'gate.check' then { 'ok' => body['area'] != 'adult', 'reason' => '', 'ttl' => 0 }
        when 'state.get' then { 'ok' => true, 'maintenance' => false, 'panic' => false, 'adult_off' => false, 'version' => 1 }
        when 'user.get' then { 'ok' => true, 'found' => true, 'active' => true, 'banned' => false, 'deleted' => false, 'username' => 'm', 'roles' => [], 'perms' => %w(social.access social.moderate), 'twofa_ok' => true }
        when 'perm.check' then { 'ok' => body['perm'] == 'social.moderate' }
        else { 'ok' => true, 'id' => 1 }
        end
      end
      Ghostnode::Gate.invalidate_all
      moderator = ghostnode_user(sub: '44')
      key = Ghostnode::Roles.key_for({ 'found' => true, 'active' => true, 'twofa_ok' => true, 'level' => '', 'perms' => ['social.moderate'] })
      give_role(moderator, Ghostnode::Roles.role_for(key))
      allow(Ghostnode::Gate).to receive(:login_method_for).and_return('oidc')
      sign_in moderator
      expect(moderator.reload.role.can?(:manage_reports)).to be true
      get "/media_proxy/#{media.id}/original"
      expect(response).to have_http_status(404)
      expect(response.headers['Content-Type'].to_s).to_not start_with('image/')
    end

    it 'does not serve the private file from the public storage path' do
      relative = media.reload.file.path(:original).delete_prefix("#{private_root}/")
      expect(File.exist?(Rails.public_path.join('system', relative))).to be false
    end
  end

  # X4: every fetch looks at the author, the blocks and the visibility again - an address handed out earlier stops working
  describe 'state at the time of the fetch' do
    let(:status) { post_marked }
    let(:path) do
      status
      signed_path
    end

    def fetch
      get path
      response.status
    end

    it 'refuses when the author suspends, deletes or blocks in either direction, and works again afterwards' do
      expect(fetch).to eq 200
      author.account.block!(viewer.account)
      expect(fetch).to eq 404
      author.account.unblock!(viewer.account)
      viewer.account.block!(author.account)
      expect(fetch).to eq 404
      viewer.account.unblock!(author.account)
      author.account.update!(suspended_at: Time.now.utc)
      expect(fetch).to eq 404
      author.account.update!(suspended_at: nil)
      expect(fetch).to eq 200
    end

    it 'refuses when the post is no longer visible to the person or is removed' do
      expect(fetch).to eq 200
      status.update_columns(visibility: Status.visibilities[:direct])
      expect(fetch).to eq 404
      status.update_columns(visibility: Status.visibilities[:private])
      expect(fetch).to eq 404
      viewer.account.follow!(author.account)
      expect(fetch).to eq 200
      status.update_columns(deleted_at: Time.now.utc)
      expect(fetch).to eq 404
    end

    it 'still shows a reported post to the staff who handle the report' do
      status
      Fabricate(:report, target_account: author.account, status_ids: [status.id])
      author.account.update!(suspended_at: Time.now.utc)
      give_role(viewer, Fabricate(:user_role, permissions: UserRole::FLAGS[:manage_reports]))
      expect(fetch).to eq 200
    end
  end

  describe 'lifetime of the address (R5d)' do
    it 'defaults to 300 seconds and is set by GHOSTSOZIALS_PRIVATE_MEDIA_TTL, clamped to 60..300' do
      expect(Ghostnode::PrivateMedia.ttl({})).to eq 300
      expect(Ghostnode::PrivateMedia.ttl({ 'GHOSTSOZIALS_PRIVATE_MEDIA_TTL' => '900' })).to eq 300
      expect(Ghostnode::PrivateMedia.ttl({ 'GHOSTSOZIALS_PRIVATE_MEDIA_TTL' => '10' })).to eq 60
      expect(Ghostnode::PrivateMedia.ttl({ 'GHOSTSOZIALS_PRIVATE_MEDIA_TTL' => '999999' })).to eq 300
      expect(Ghostnode::PrivateMedia.ttl({ 'GHOSTSOZIALS_PRIVATE_MEDIA_TTL' => 'abc' })).to eq 300
      expect(Ghostnode::PrivateMedia.ttl({ 'GHOSTSOZIALS_PRIVATE_MEDIA_TTL' => '-5' })).to eq 300
      expect(Ghostnode::PrivateMedia.ttl({ 'GHOSTSOZIALS_PRIVATE_MEDIA_TTL' => '' })).to eq 300
    end

    it 'signs and accepts addresses up to the configured lifetime, no longer' do
      post_marked
      now = Time.now.to_i
      ClimateControl.modify(GHOSTSOZIALS_PRIVATE_MEDIA_TTL: '120') do
        path = signed_path(now: now)
        expect(path.split('/')[6].to_i).to eq(now + 120)
        get path
        expect(response).to have_http_status(200)
        get signed_path(now: now + 100) # signed for later than now + ttl is refused
        expect(response).to have_http_status(404)
      end
      # an address with the default lifetime is refused when the lifetime is shorter
      long = signed_path(now: now)
      ClimateControl.modify(GHOSTSOZIALS_PRIVATE_MEDIA_TTL: '120') { get long }
      expect(response).to have_http_status(404)
    end

    it 'never signs for longer than 300 seconds, whatever the setting says' do
      post_marked
      now = Time.now.to_i
      ClimateControl.modify(GHOSTSOZIALS_PRIVATE_MEDIA_TTL: '3600') do
        expect(signed_path(now: now).split('/')[6].to_i).to eq(now + 300)
      end
    end
  end

  describe 'gate answer cache of the delivery (R5d)' do
    let(:cache) { ActiveSupport::Cache::MemoryStore.new }

    before do
      post_marked
      allow(Rails).to receive(:cache).and_return(cache)
      Ghostnode::Gate.invalidate_all
      allow(Ghostnode::Gate).to receive(:adult?).and_call_original
    end

    it 'asks the gate once per viewer within 15 seconds (positive answer)' do
      2.times do
        get signed_path
        expect(response).to have_http_status(200)
      end
      expect(Ghostnode::Gate).to have_received(:adult?).once
    end

    it 'asks the gate again after 15 seconds' do
      get signed_path
      travel 16.seconds do
        get signed_path
        expect(response).to have_http_status(200)
      end
      expect(Ghostnode::Gate).to have_received(:adult?).twice
    end

    it 'keeps a negative answer for 15 seconds as well' do
      stub_gate(adult_subs: ['42'])
      get signed_path
      expect(response).to have_http_status(404)
      allow(Ghostnode::Gate).to receive(:adult?).and_return(true) # the viewer would pass now (no user.changed: same epoch)
      get signed_path
      expect(response).to have_http_status(404)
      travel 16.seconds do
        get signed_path
        expect(response).to have_http_status(200)
      end
    end

    it 'keeps the answers apart per viewer' do
      get signed_path(media, viewer.account)
      get signed_path(media, author.account)
      expect(Ghostnode::Gate).to have_received(:adult?).twice
    end

    it 'lets a panic win at once, although a "yes" is cached (the global state is read on every request)' do
      get signed_path
      expect(response).to have_http_status(200)
      stub_gate(panic: true)
      get signed_path
      expect(response).to have_http_status(404)
      expect(response.headers).to_not have_key('X-Accel-Redirect')
    end

    it 'denies on any error and caches nothing then' do
      allow(Ghostnode::Gate).to receive(:adult?).and_raise(StandardError, 'boom')
      get signed_path
      expect(response).to have_http_status(404)
      expect(cache.read("ghostnode:private_media:gate:#{viewer.account_id}")).to be_nil
      allow(Rails.cache).to receive(:read).and_raise(StandardError, 'cache down')
      get signed_path
      expect(response).to have_http_status(404)
    end

    it 'does not use a cached yes after user.changed (the gate epoch is part of the key)' do
      get signed_path
      expect(response).to have_http_status(200)
      stub_gate(adult_subs: ['42']) # the viewer lost the right
      Ghostnode::Gate.invalidate_user('43')
      get signed_path
      expect(response).to have_http_status(404)
    end

    it 'denies a suspended viewer and a disabled user even when the gate would say yes' do
      viewer.account.suspend!
      get signed_path
      expect(response).to have_http_status(404)
      viewer.account.unsuspend!
      get signed_path
      expect(response).to have_http_status(200)
      viewer.update_columns(disabled: true)
      Rails.cache.clear
      get signed_path
      expect(response).to have_http_status(404)
    end

    it 'checks the signature before the cache (a forged address never reaches it)' do
      get signed_path.sub(%r{/[A-Za-z0-9_-]{43}\z}, "/#{'A' * 43}")
      expect(response).to have_http_status(404)
      expect(Ghostnode::Gate).to_not have_received(:adult?)
    end

    it 'does not cache for callers that ask for a fresh answer (default of resolve)' do
      path = signed_path
      2.times do
        id, kind, style, exp, viewer_id, sig = path.split('/')[3..]
        expect(Ghostnode::PrivateMedia.resolve(id, kind, style, exp, viewer_id, sig)).to be_present
      end
      expect(Ghostnode::Gate).to have_received(:adult?).twice
    end
  end

  describe 'moving one attachment (R5d)' do
    let(:status) { Fabricate(:status, account: author.account, text: 'x') }

    before { media.update_columns(status_id: status.id) }

    def sqls_during
      sqls = []
      callback = ->(*, payload) { sqls << payload[:sql] }
      ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') { yield }
      sqls
    end

    it 'takes a row lock on the attachment before it moves any file' do
      status.update_columns(adult_mark: true)
      sqls = sqls_during { ActiveRecord::Base.transaction { Ghostnode::PrivateMedia.sync(media.reload, true) } }
      lock_index = sqls.index { |sql| sql.include?('media_attachments') && sql.include?('FOR UPDATE') }
      expect(lock_index).to be_present
      expect(media.reload).to be_ghostnode_private
    end

    it 'does nothing when another move already happened (stale copy in memory, flag wrong in memory)' do
      stale = MediaAttachment.find(media.id)
      status.update_columns(adult_mark: true)
      ActiveRecord::Base.transaction { Ghostnode::PrivateMedia.sync_status(status.reload) }
      expect(media.reload).to be_ghostnode_private
      private_path = media.file.path(:original)

      expect(FileUtils).to_not receive(:cp)
      ActiveRecord::Base.transaction { Ghostnode::PrivateMedia.sync(stale, true) }
      expect(stale).to be_ghostnode_private # learned the real place under the lock
      expect(File.file?(private_path)).to be true
    end

    it 'moves back based on the real place, not on the stale flag in memory' do
      status.update_columns(adult_mark: true)
      ActiveRecord::Base.transaction { Ghostnode::PrivateMedia.sync_status(status.reload) }
      stale = MediaAttachment.find(media.id) # flag true
      status.update_columns(adult_mark: false)
      ActiveRecord::Base.transaction { Ghostnode::PrivateMedia.sync_status(status.reload) } # now public again
      expect(media.reload).to_not be_ghostnode_private
      public_path = media.file.path(:original)
      expect(File.file?(public_path)).to be true

      # the stale copy still says "private": a second unmark through it must neither copy nor lose the file
      expect(FileUtils).to_not receive(:cp)
      ActiveRecord::Base.transaction { Ghostnode::PrivateMedia.sync(stale, false) }
      expect(File.file?(public_path)).to be true
      expect(media.reload).to_not be_ghostnode_private
    end

    it 'two alternating moves of the same attachment keep exactly one copy of each file' do
      status.update_columns(adult_mark: true)
      a = MediaAttachment.find(media.id)
      b = MediaAttachment.find(media.id)
      ActiveRecord::Base.transaction { Ghostnode::PrivateMedia.sync(a, true) }
      ActiveRecord::Base.transaction { Ghostnode::PrivateMedia.sync(b, false) }
      ActiveRecord::Base.transaction { Ghostnode::PrivateMedia.sync(a, true) }
      media.reload
      expect(media).to be_ghostnode_private
      expect(File.file?(media.file.path(:original))).to be true
      media.ghostnode_private = false
      expect(File.exist?(media.file.path(:original))).to be false
    end
  end

  describe 'secret' do
    it 'derives the key from the secret base when no own secret is set, and prefers an own one' do
      path = signed_path
      ClimateControl.modify(GHOSTSOZIALS_MEDIA_SECRET: 'a' * 40) do
        expect(Ghostnode::PrivateMedia.signature_ok?(media.id, 'f', 'original', path.split('/')[6], viewer.account_id, path.split('/').last)).to be false
      end
    end
  end

  describe 'logging (R5d)' do
    it 'writes nothing of the signed address to the Rails log, while other requests are logged' do
      io = StringIO.new
      logger = ActiveSupport::Logger.new(io)
      allow(Rails).to receive(:logger).and_return(logger)
      get signed_path
      get '/api/v1/instance'
      log = io.string
      expect(log).to_not include('/gn/m/')
      expect(log).to include('/api/v1/instance')
    end

    it 'stays silent and still answers when Rails.logger is a plain Logger without #silence (as after tootctl swapped it)' do
      io = StringIO.new
      logger = Logger.new(io)
      allow(Rails).to receive(:logger).and_return(logger)
      get signed_path
      expect(response.status).to be_in([200, 404])
      expect(io.string).to_not include('/gn/m/')
      expect(logger.level).to eq(Logger::DEBUG)
    end

    it 'puts the action on the lograge ignore list (lograge is loaded in production only, so the initializer is checked)' do
      source = Rails.root.join('config/initializers/ghostnode_private_media_log.rb').read
      expect(source).to include("config.lograge.ignore_actions").and include("'Ghostnode::PrivateMediaController#show'")
    end
  end
end
