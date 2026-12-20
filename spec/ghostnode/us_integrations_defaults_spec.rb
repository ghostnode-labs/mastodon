# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode fork: US / third-party integrations must stay off unless the operator turns them on (docs/us-integrations.md).
# These are the defaults of the config files without any provider environment variable (as in CI); the production values
# come from the root-script role (ghostnode-labs/ghostenode server/module/37-mastodon.sh).
require 'rails_helper'

RSpec.describe 'GhostNode integration defaults' do # rubocop:disable RSpec/DescribeClass
  it 'has no translation provider configured' do
    expect(TranslationService.configured?).to be false
  end

  it 'stores media on the own file system (no S3, Swift or Azure)' do
    expect(Rails.configuration.x.use_s3).to be false
    expect(Rails.configuration.x.use_swift).to be false
    expect(Paperclip::Attachment.default_options[:storage]).to eq :filesystem
  end

  it 'has no captcha keys' do
    expect(Rails.configuration.x.captcha.secret_key).to be_blank
    expect(Rails.configuration.x.captcha.site_key).to be_blank
  end

  it 'has no donation campaign endpoint' do
    # config/mastodon.yml (DONATION_CAMPAIGNS_URL) and the key the controller reads
    expect(Rails.configuration.x.mastodon.donation_campaigns[:api_url]).to be_blank
    expect(Rails.configuration.x.donation_campaigns.api_url).to be_blank
  end

  it 'has no cache buster (CDN purge) configured' do
    expect(Rails.configuration.x.cache_buster.enabled).to be false
  end
end
