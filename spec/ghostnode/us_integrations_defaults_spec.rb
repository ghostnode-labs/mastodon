# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode fork: US / third-party integrations must stay off unless the operator turns them on (docs/us-integrations.md).
require 'rails_helper'

RSpec.describe 'GhostNode integration defaults' do # rubocop:disable RSpec/DescribeClass
  it 'has no translation provider configured' do
    expect(TranslationService.configured?).to be false
  end

  it 'does not use S3 object storage' do
    expect(Rails.configuration.x.use_s3).to be false
  end

  it 'has no captcha keys' do
    expect(Rails.configuration.x.captcha.secret_key).to be_blank
    expect(Rails.configuration.x.captcha.site_key).to be_blank
  end

  it 'has no donation campaign endpoint' do
    expect(Rails.configuration.x.donation_campaigns.api_url).to be_blank
  end
end
