# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

RSpec.describe 'Ghostnode peer.list: picture addresses', :ghostnode, type: :request do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  after { FileUtils.rm_rf(Rails.root.join('tmp', 'ghostnode_private_media')) }

  let(:author) { ghostnode_user(sub: '42') }
  let(:viewer) { ghostnode_user(sub: '43') }

  before do
    stub_open_site
    Ghostnode::Gate.invalidate_all
  end

  it 'works on the delivery of the private storage, without any session' do
    media = Fabricate(:media_attachment, account: author.account)
    status = Fabricate(:status, account: author.account, text: 'x')
    status.update_columns(adult_mark: true, sensitive: true)
    media.update!(status_id: status.id)
    Ghostnode::PrivateMedia.sync_status(status)
    viewer
    path = Ghostnode::PeerList.call('viewer' => '43', 'subs' => ['42'], 'before' => '', 'limit' => 1)['items'].first['media'].first['path']
    get path
    expect(response).to have_http_status(200)
    expect(response.headers['X-Accel-Redirect']).to start_with('/gn-private/')
    expect(response.headers['Cache-Control']).to include('no-store')
    expect(response.headers).to_not include('Cross-Origin-Resource-Policy')
  end
end
