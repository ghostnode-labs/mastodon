# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# Copyright (C) GhostNode Labs

require 'rails_helper'

# Stage R3: no joinmastodon.org / store links in user-facing places, own product name in mails and the manifest.
RSpec.describe 'GhostNode branding' do # rubocop:disable RSpec/DescribeClass
  describe Ghostnode::Links do
    it 'has own default links and lets the environment override them' do
      expect(described_class.home).to eq 'https://ghostnode-labs.dev/'
      expect(described_class.apps).to eq described_class.help

      ClimateControl.modify GHOSTNODE_APPS_URL: 'https://apps.example.test/' do
        expect(described_class.apps).to eq 'https://apps.example.test/'
      end
    end
  end

  describe ManifestSerializer do
    let(:manifest) { described_class.new(InstancePresenter.new, scope: nil).as_json }

    it 'does not point to the Mastodon store apps' do
      expect(manifest[:related_applications]).to eq []
      expect(manifest[:prefer_related_applications]).to be false
      expect(manifest.to_s).to_not include('joinmastodon')
    end
  end

  describe 'welcome mail' do
    let(:user) { Fabricate(:user) }
    let(:mail) { UserMailer.welcome(user) }

    it 'shows the product name and the neutral apps link, no store buttons' do
      body = mail.parts.map { |part| part.body.decoded }.join
      expect(body).to include(Ghostnode::Links.apps)
      expect(body).to_not include('apps.apple.com')
      expect(body).to_not include('play.google.com')
      expect(body).to_not include('joinmastodon.org')
      expect(body).to_not include('alt="Mastodon"')
    end

    it 'has the GhostSocials subject in the supported locales' do
      %i(de en fr ja).each do |locale|
        expect(I18n.t('user_mailer.welcome.subject', locale: locale)).to include('GhostSocials')
      end
    end
  end
end
