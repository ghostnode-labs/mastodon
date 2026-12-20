# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

# GhostNode fork, stage R4: image limit from the configuration, Discover grid, albums (model, REST, ActivityPub).
RSpec.describe Ghostnode::Photos do
  describe '.max_media_attachments' do
    it 'defaults to 10' do
      expect(described_class.max_media_attachments({})).to eq 10
    end

    it 'takes the configured value and never more than 10' do
      expect(described_class.max_media_attachments('GHOSTNODE_MAX_MEDIA_ATTACHMENTS' => '6')).to eq 6
      expect(described_class.max_media_attachments('GHOSTNODE_MAX_MEDIA_ATTACHMENTS' => '99')).to eq 10
      expect(described_class.max_media_attachments('GHOSTNODE_MAX_MEDIA_ATTACHMENTS' => '0')).to eq 1
    end

    it 'ignores values that are no plain numbers' do
      expect(described_class.max_media_attachments('GHOSTNODE_MAX_MEDIA_ATTACHMENTS' => '-3')).to eq 10
      expect(described_class.max_media_attachments('GHOSTNODE_MAX_MEDIA_ATTACHMENTS' => 'many')).to eq 10
    end

    it 'is what the posting limit and the instance API use' do
      expect(Status::MEDIA_ATTACHMENTS_LIMIT).to eq described_class.max_media_attachments
    end
  end

  describe '.federable?' do
    it 'allows public and unlisted posts only' do
      expect(described_class.federable?(Fabricate(:status, visibility: :public))).to be true
      expect(described_class.federable?(Fabricate(:status, visibility: :unlisted))).to be true
      expect(described_class.federable?(Fabricate(:status, visibility: :private))).to be false
      expect(described_class.federable?(Fabricate(:status, visibility: :direct))).to be false
    end
  end
end
