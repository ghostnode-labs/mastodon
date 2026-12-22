# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

# GhostNode (stage R5e): "always expand content warnings" and "show all media" only behind the gate - on reading and on saving.
RSpec.describe 'Ghostnode reading settings', :ghostnode, type: :request do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  let(:user) { ghostnode_user(sub: '43') }
  let(:token) { Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: 'read write') }
  let(:headers) { { 'Authorization' => "Bearer #{token.token}" } }

  def stub_gate(open:, panic: false)
    stub_site do |act, body|
      case act
      when 'gate.check'
        ok = body['area'] != 'adult' || open
        { 'ok' => ok, 'reason' => ok ? '' : 'denied', 'ttl' => 0 }
      when 'state.get' then { 'ok' => true, 'maintenance' => false, 'panic' => panic, 'adult_off' => panic, 'version' => 1 }
      when 'user.get' then { 'ok' => true, 'found' => true, 'active' => true, 'banned' => false, 'deleted' => false, 'username' => 'u', 'roles' => [], 'perms' => [], 'twofa_ok' => true }
      when 'perm.check' then { 'ok' => false }
      else { 'ok' => true, 'id' => 1 }
      end
    end
    Ghostnode::Gate.invalidate_all
  end

  def store_wish
    user.settings.update('web.display_media' => 'show_all', 'web.expand_content_warnings' => true)
    user.save!
  end

  def stored
    settings = user.reload.settings
    [settings['web.display_media'], settings['web.expand_content_warnings']]
  end

  def preferences
    get '/api/v1/preferences', headers: headers
    response.parsed_body.values_at('reading:expand:media', 'reading:expand:spoilers')
  end

  def meta
    presenter = InitialStatePresenter.new(current_account: user.account, token: token.token, settings: {})
    ActiveModelSerializers::SerializableResource.new(presenter, serializer: InitialStateSerializer).as_json[:meta].values_at(:display_media, :expand_spoilers)
  end

  def sign_in_with_ghostid
    allow(Ghostnode::Gate).to receive(:login_method_for).and_return('oidc')
    sign_in user
  end

  def page
    get '/settings/preferences/appearance'
    Nokogiri::HTML5(response.body)
  end

  context 'with old stored wishes' do
    before { store_wish }

    it 'gives the restricted values without the gate and keeps the wish' do
      stub_gate(open: false)
      expect(preferences).to eq ['default', false]
      expect(meta).to eq ['default', false]
      expect(user.show_all_media?).to be false
      expect(stored).to eq ['show_all', true]
    end

    it 'gives the wish with the gate' do
      stub_gate(open: true)
      expect(preferences).to eq ['show_all', true]
      expect(meta).to eq ['show_all', true]
    end

    it 'closes at once on panic and when the website does not answer' do
      stub_gate(open: true, panic: true)
      expect(preferences).to eq ['default', false]
      stub_request(:post, "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php").to_return(status: 500)
      Ghostnode::Gate.invalidate_all
      expect(meta).to eq ['default', false]
    end

    it 'locks the settings page without the gate, and saving it keeps the wish' do
      stub_gate(open: false)
      sign_in_with_ghostid
      doc = page
      expect(doc.at_css('input[type=radio][value=show_all]')['disabled']).to be_present
      expect(doc.at_css('input[type=radio][value=default]')['checked']).to be_present
      box = doc.at_css('input[type=checkbox][name="user[settings_attributes][web.expand_content_warnings]"]')
      expect([box['disabled'].present?, box['checked'].present?]).to eq [true, false]
      expect(response.body).to include(I18n.t('ghostnode.locked_option'))
      expect(response.body).to_not include('18+')

      put '/settings/preferences/appearance', params: { user: { settings_attributes: { 'web.display_media' => 'default' } } }
      expect(stored).to eq ['show_all', true]
    end

    it 'shows the options unlocked with the gate' do
      stub_gate(open: true)
      sign_in_with_ghostid
      doc = page
      expect(doc.at_css('input[type=radio][value=show_all]')['disabled']).to be_nil
      expect(doc.at_css('input[type=radio][value=show_all]')['checked']).to be_present
      expect(response.body).to_not include(I18n.t('ghostnode.locked_option'))
    end
  end

  it 'does not take a forged request to switch the options on' do
    stub_gate(open: false)
    sign_in_with_ghostid
    put '/settings/preferences/appearance', params: { user: { settings_attributes: { 'web.display_media' => 'show_all', 'web.expand_content_warnings' => '1' } } }
    expect(stored).to eq ['default', false]

    user.update!(settings_attributes: { 'web.display_media': 'show_all', 'web.expand_content_warnings': true })
    expect(stored).to eq ['default', false]
  end

  it 'still allows the other choices without the gate, and everything with it' do
    stub_gate(open: false)
    user.update!(settings_attributes: { 'web.display_media' => 'hide_all', 'web.reduce_motion' => '1' })
    expect(stored.first).to eq 'hide_all'
    expect(user.settings['web.reduce_motion']).to be true

    stub_gate(open: true)
    user.update!(settings_attributes: { 'web.display_media' => 'show_all', 'web.expand_content_warnings' => '1' })
    expect(stored).to eq ['show_all', true]
  end

  it 'never serves "show all" to people who are not signed in' do
    Setting.display_media = 'show_all'
    presenter = InitialStatePresenter.new(settings: {})
    meta = ActiveModelSerializers::SerializableResource.new(presenter, serializer: InitialStateSerializer).as_json[:meta]
    expect(meta[:display_media]).to eq 'default'
  end
end
