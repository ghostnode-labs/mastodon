# frozen_string_literal: true

require 'rails_helper'

# GhostNode fork: admin-adjustable post length.
RSpec.describe StatusLengthValidator do
  subject { described_class.new }

  let(:account) { Fabricate(:account) }

  def status_with(length)
    Status.new(account: account, text: 'a' * length, local: true)
  end

  it 'uses 500 characters by default' do
    expect(described_class.max_chars).to eq 500
  end

  context 'with a limit of 2000' do
    before { Setting.status_character_limit = 2000 }

    it 'accepts posts up to the limit' do
      status = status_with(2000)
      subject.validate(status)
      expect(status.errors).to be_empty
    end

    it 'rejects longer posts' do
      status = status_with(2001)
      subject.validate(status)
      expect(status.errors[:text]).to be_present
    end

    it 'reports the limit in the instance API' do
      expect(REST::InstanceSerializer.new(InstancePresenter.new).serializable_hash.dig(:configuration, :statuses, :max_characters)).to eq 2000
    end
  end

  it 'falls back to 500 for values outside the allowed range' do
    Setting.status_character_limit = 999_999
    expect(described_class.max_chars).to eq 500
  end

  describe 'admin form' do
    it 'rejects values outside 500–10000' do
      form = Form::AdminSettings.new(status_character_limit: '20000')
      expect(form).to_not be_valid
      expect(form.errors[:status_character_limit]).to be_present
    end

    it 'saves a valid value' do
      form = Form::AdminSettings.new(status_character_limit: '3000')
      expect(form.save).to be_truthy
      expect(described_class.max_chars).to eq 3000
    end
  end
end
