# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# Copyright (C) GhostNode Labs

require 'rails_helper'

RSpec.describe Ghostnode::Version do
  it 'is a semantic version independent of the Mastodon base version' do
    expect(described_class::STRING).to match(/\A\d+\.\d+\.\d+\z/)
  end

  it 'reaches the web app through the initial state meta' do
    state = InitialStateSerializer.new(
      InitialStatePresenter.new(settings: {}, current_account: nil, push_subscription: nil),
      scope: nil
    ).as_json

    expect(state.dig(:meta, :ghostnode_version)).to eq described_class::STRING
  end
end
