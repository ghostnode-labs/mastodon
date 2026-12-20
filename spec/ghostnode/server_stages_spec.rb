# frozen_string_literal: true

require 'rails_helper'

# GhostNode: the separate server list (stage R5a). Neutral words on purpose.
RSpec.describe 'Ghostnode server stages', :ghostnode, type: :request do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  let(:domain) { 'listed.example' }
  let(:moderator) { ghostnode_user(sub: '42') }
  let(:no_admin) { { admin: { 'ok' => false, 'reason' => 'forbidden', 'ttl' => 15 } } }

  def sign_in_with_ghostid(account_user)
    allow(Ghostnode::Gate).to receive(:login_method_for).and_return('oidc')
    sign_in account_user
  end

  # federation moderator on the website; adult: whether the gate of the 18+ check point opens for the person
  def stub_federation_moderator(adult:)
    adult_gate = { 'ok' => adult, 'reason' => adult ? '' : 'denied', 'ttl' => 0 }
    stub_open_site(gates: no_admin.merge(adult: adult_gate), perms: ['federation.moderate'], user: { 'perms' => %w(social.access federation.moderate) })
    give_role(moderator, Ghostnode::Roles.role_for('federation'))
  end

  describe Ghostnode::AdultDomain do
    before { described_class.create!(domain: domain) }

    it 'finds the host and its subdomains, nothing else' do
      expect(described_class.match(domain)).to eq domain
      expect(described_class.match('media.cdn.listed.example')).to eq domain
      expect(described_class.match('unlisted.example')).to be_nil
      expect(described_class.match('notlisted.example')).to be_nil
      expect(described_class.match(nil)).to be_nil
    end

    it 'acts like a suspension for Mastodon (DomainBlock) without being a domain block' do
      expect(DomainBlock.suspend?(domain)).to be true
      expect(DomainBlock.blocked?('a.listed.example')).to be true
      expect(DomainBlock.reject_media?(domain)).to be true
      expect(DomainBlock.silence?(domain)).to be false
      expect(DomainBlock.suspend?('other.example')).to be false
      expect(DomainBlock.rule_for(domain)).to be_nil # the admin pages that use rule_for never see the list
      expect(DomainBlock.exists?).to be false
    end

    it 'hands out an in-memory suspension rule to the account processing and keeps a real stricter rule' do
      rule = Ghostnode::DomainRule.rule_for(domain, nil)
      expect(rule).to be_suspend
      expect(rule).to be_new_record
      real = Fabricate(:domain_block, domain: 'real.example', severity: :suspend)
      expect(Ghostnode::DomainRule.rule_for('real.example', real)).to eq real
      expect(Ghostnode::DomainRule.rule_for('free.example', nil)).to be_nil
    end
  end

  describe Ghostnode::AdultDomains do
    let(:account) { Fabricate(:account) }

    it 'adds by host, queues the job and the audit entry' do
      result = described_class.add('HTTPS://Listed.Example/some/path', by: account)
      expect(result).to have_attributes(ok: true, reason: :added)
      expect(Ghostnode::AdultDomain.pluck(:domain)).to eq [domain]
      expect(Ghostnode::AdultDomainWorker.jobs.size).to eq 1
      expect(Ghostnode::AuditWorker.jobs.map { |j| j['args'].first['action'] }).to include('server_stage.add')
    end

    it 'says ok for a host that is already there and refuses nonsense' do
      Ghostnode::AdultDomain.create!(domain: domain)
      expect(described_class.add(domain, by: account).ok).to be true
      expect(described_class.add('not a host', by: account).ok).to be false
      expect(described_class.add('', by: account).ok).to be false
      expect(Ghostnode::AdultDomain.count).to eq 1
    end

    it 'suspends the accounts of the server like a domain block and lifts exactly that again' do
      remote = Fabricate(:account, domain: domain, username: 'someone')
      other = Fabricate(:account, domain: 'fine.example', username: 'someone')
      record = Ghostnode::AdultDomain.create!(domain: domain)
      Ghostnode::AdultDomainWorker.new.perform(record.id, 'add')
      expect(remote.reload).to be_suspended
      expect(other.reload).to_not be_suspended

      described_class.remove(record, by: account)
      Ghostnode::AdultDomainWorker.drain
      expect(remote.reload).to_not be_suspended
    end

    it 'does not lift a server that a real domain block or a still listed parent domain suspends' do
      blocked = Fabricate(:account, domain: "a.#{domain}", username: 'a')
      parent_listed = Fabricate(:account, domain: "b.#{domain}", username: 'b')
      record = Ghostnode::AdultDomain.create!(domain: "a.#{domain}")
      second = Ghostnode::AdultDomain.create!(domain: "b.#{domain}")
      [record, second].each { |r| Ghostnode::AdultDomainWorker.new.perform(r.id, 'add') }
      Fabricate(:domain_block, domain: "a.#{domain}", severity: :suspend)
      Ghostnode::AdultDomain.create!(domain: domain)
      described_class.remove(record, by: account)
      described_class.remove(second, by: account)
      Ghostnode::AdultDomainWorker.drain
      expect(blocked.reload).to be_suspended
      expect(parent_listed.reload).to be_suspended
    end

    it 'does not lift a suspension that came from somewhere else' do
      remote = Fabricate(:account, domain: domain, username: 'x')
      remote.suspend!(origin: :local)
      record = Ghostnode::AdultDomain.create!(domain: domain)
      described_class.remove(record, by: account)
      Ghostnode::AdultDomainWorker.drain
      expect(remote.reload).to be_suspended
    end
  end

  describe '/admin/server_stages' do
    before { Ghostnode::AdultDomain.create!(domain: domain) }

    it 'is a 404 without a word of the list for a federation moderator who does not pass the gate' do
      stub_federation_moderator(adult: false)
      sign_in_with_ghostid moderator
      get '/admin/server_stages'
      expect(response).to have_http_status(404)
      expect(response.body).to_not include(domain)
    end

    it 'shows the list to a federation moderator who passes the gate' do
      stub_federation_moderator(adult: true)
      sign_in_with_ghostid moderator
      get '/admin/server_stages'
      expect(response).to have_http_status(200)
      expect(response.body).to include(domain)
    end

    it 'is forbidden for everybody without federation.moderate, passing the gate or not' do
      stub_open_site(gates: no_admin, perms: ['social.moderate'], user: { 'perms' => %w(social.access social.moderate) })
      give_role(moderator, Ghostnode::Roles.role_for('moderation'))
      sign_in_with_ghostid moderator
      get '/admin/server_stages'
      expect(response).to have_http_status(403)
      expect(response.body).to_not include(domain)
    end

    it 'is not found by anonymous visitors and ordinary accounts' do
      get '/admin/server_stages'
      expect(response.status).to be_in([302, 401, 403, 404])
      expect(response.body).to_not include(domain)
      stub_open_site(gates: no_admin, perms: [])
      sign_in_with_ghostid moderator
      get '/admin/server_stages'
      expect(response).to have_http_status(403)
    end

    it 'has no link and no word in the admin navigation for a moderator behind no gate' do
      stub_federation_moderator(adult: false)
      sign_in_with_ghostid moderator
      get '/admin/instances'
      expect(response).to have_http_status(200)
      expect(response.body).to_not include('server_stages')
      expect(response.body).to_not include(I18n.t('ghostnode.server_stages.title'))
      expect(response.body).to_not include(domain)
    end

    it 'has the link in the admin navigation for a moderator behind the gate' do
      stub_federation_moderator(adult: true)
      sign_in_with_ghostid moderator
      get '/admin/instances'
      expect(response.body).to include('/admin/server_stages')
    end

    it 'adds a host without showing the list (same neutral answer whether it exists or not)' do
      stub_federation_moderator(adult: false)
      sign_in_with_ghostid moderator
      post '/admin/server_stages', params: { domain: 'new.example' }
      expect(response).to redirect_to(admin_instances_path)
      expect(flash[:notice]).to eq I18n.t('ghostnode.server_stages.saved')
      expect(Ghostnode::AdultDomain.exists?(domain: 'new.example')).to be true
      post '/admin/server_stages', params: { domain: domain }
      expect(response).to redirect_to(admin_instances_path)
      expect(flash[:notice]).to eq I18n.t('ghostnode.server_stages.saved')
    end

    it 'does not let a moderator without the gate remove an entry' do
      stub_federation_moderator(adult: false)
      sign_in_with_ghostid moderator
      delete "/admin/server_stages/#{Ghostnode::AdultDomain.first.id}"
      expect(response).to have_http_status(404)
      expect(Ghostnode::AdultDomain.count).to eq 1
    end

    it 'lets a moderator behind the gate remove an entry' do
      stub_federation_moderator(adult: true)
      sign_in_with_ghostid moderator
      delete "/admin/server_stages/#{Ghostnode::AdultDomain.first.id}"
      expect(response).to redirect_to(ghostnode_server_stages_path)
      expect(Ghostnode::AdultDomain.count).to eq 0
    end

    it 'shows the list nowhere else: not in the instances list, not in the domain blocks' do
      stub_federation_moderator(adult: true)
      sign_in_with_ghostid moderator
      get '/admin/instances'
      expect(response.body).to_not include(domain)
      get '/api/v1/instance/domain_blocks'
      expect(response.body).to_not include(domain)
      expect(Rails.application.routes.recognize_path('/admin/domain_blocks')).to be_present
    end
  end
end
