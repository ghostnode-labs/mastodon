# frozen_string_literal: true

require 'rails_helper'

# GhostNode fork: backfill of remote accounts' older posts.
RSpec.describe Ghostnode::BackfillAccountWorker do
  let(:account) { Fabricate(:account, domain: 'remote.example', protocol: :activitypub, uri: 'https://remote.example/users/bob', outbox_url: 'https://remote.example/users/bob/outbox') }

  it 'is a pull queue worker' do
    expect(described_class.get_sidekiq_options).to include('queue' => 'pull', 'retry' => 1)
  end

  it 'calls the service when enabled' do
    Setting.ghostnode_backfill_enabled = true
    service = instance_double(Ghostnode::BackfillAccountService, call: 0)
    allow(Ghostnode::BackfillAccountService).to receive(:new).and_return(service)

    described_class.new.perform(account.id)

    expect(service).to have_received(:call).with(account)
  end

  it 'does nothing when disabled' do
    allow(Ghostnode::BackfillAccountService).to receive(:new)

    described_class.new.perform(account.id)

    expect(Ghostnode::BackfillAccountService).to_not have_received(:new)
  end

  it 'ignores missing accounts' do
    Setting.ghostnode_backfill_enabled = true

    expect { described_class.new.perform(0) }.to_not raise_error
  end
end
