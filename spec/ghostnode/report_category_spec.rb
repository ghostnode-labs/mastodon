# frozen_string_literal: true

require 'rails_helper'

# GhostNode: only the hook of the report category (stage R5a), the wording follows in R5b.
RSpec.describe Ghostnode::ReportCategory, :ghostnode do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  let(:reporter) { ghostnode_user(sub: '42').account }
  let(:target) { Fabricate(:account) }

  it 'exists as a category' do
    expect(Report.categories).to include('ghostnode_unmarked_sensitive' => 9_000)
  end

  it 'is refused for a reporter who does not pass the gate (for them it does not exist)' do
    stub_open_site(gates: { adult: { 'ok' => false, 'reason' => 'denied', 'ttl' => 0 } })
    report = Report.new(account: reporter, target_account: target, category: 'ghostnode_unmarked_sensitive')
    expect(report).to_not be_valid
    expect(report.errors.details[:category].pluck(:error)).to eq [:inclusion]
  end

  it 'is refused when the website is silent (fail closed)' do
    stub_request(:post, "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php").to_timeout
    expect(Report.new(account: reporter, target_account: target, category: 'ghostnode_unmarked_sensitive')).to_not be_valid
  end

  it 'is allowed for a reporter behind the gate' do
    stub_open_site
    expect(Report.new(account: reporter, target_account: target, category: 'ghostnode_unmarked_sensitive')).to be_valid
  end

  it 'leaves the other categories alone' do
    expect(Report.new(account: reporter, target_account: target, category: 'spam')).to be_valid
  end
end
