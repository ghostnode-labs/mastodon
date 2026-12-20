# frozen_string_literal: true

require 'rails_helper'

# GhostNode: roles come from the website, never from local editing (stage R5a).
RSpec.describe Ghostnode::Roles, :ghostnode do
  around { |example| ClimateControl.modify(ghostnode_env) { example.run } }

  let(:site_url) { "#{GhostnodeSiteHelpers::SITE_URL}/sozapi.php" }
  let(:base) { { 'found' => true, 'active' => true, 'banned' => false, 'deleted' => false, 'twofa_ok' => true, 'perms' => [], 'level' => '' } }

  describe '.key_for' do
    {
      'social.moderate' => 'moderation',
      'federation.moderate' => 'federation',
    }.each do |perm, key|
      it "maps #{perm} to #{key}" do
        expect(described_class.key_for(base.merge('perms' => [perm]))).to eq key
      end
    end

    it 'maps both moderation rights to the combined role' do
      expect(described_class.key_for(base.merge('perms' => %w(social.access social.moderate federation.moderate)))).to eq 'moderation_federation'
    end

    it 'maps the website levels admin and owner' do
      expect(described_class.key_for(base.merge('level' => 'admin'))).to eq 'admin'
      expect(described_class.key_for(base.merge('level' => 'owner'))).to eq 'owner'
    end

    it 'gives nothing for plain access, a missing answer or any doubt' do
      expect(described_class.key_for(base.merge('perms' => ['social.access']))).to be_nil
      expect(described_class.key_for(nil)).to be_nil
      expect(described_class.key_for(base.merge('perms' => ['social.moderate'], 'twofa_ok' => false))).to be_nil
      expect(described_class.key_for(base.merge('perms' => ['social.moderate'], 'active' => false))).to be_nil
      expect(described_class.key_for(base.merge('perms' => ['social.moderate'], 'banned' => true))).to be_nil
      expect(described_class.key_for(base.merge('level' => 'admin', 'deleted' => true))).to be_nil
      expect(described_class.key_for(base.merge('level' => 'admin', 'found' => false))).to be_nil
      expect(described_class.key_for(base.merge('level' => 'superuser'))).to be_nil
    end
  end

  describe '.role_for' do
    it 'creates the managed roles with exactly the mapped permissions', :aggregate_failures do
      moderation = described_class.role_for('moderation')
      expect(moderation.can?(:manage_reports, :manage_users)).to be true
      expect(moderation.can?(:manage_federation)).to be false
      expect(moderation.can?(:manage_settings, :manage_roles, :manage_webhooks, :manage_rules, :manage_announcements)).to be false
      expect(moderation).to_not be_require_2fa

      federation = described_class.role_for('federation')
      expect(federation.can?(:manage_federation)).to be true
      expect(federation.can?(:manage_reports, :manage_users, :manage_settings)).to be false

      both = described_class.role_for('moderation_federation')
      expect(both.can?(:manage_federation, :manage_reports)).to be true
      expect(both.can?(:manage_settings)).to be false

      expect(described_class.role_for('admin')).to be_administrator
      expect(described_class.role_for('owner')).to be_administrator
      expect(described_class.role_for('owner').position).to be > described_class.role_for('admin').position
    end

    it 'is idempotent and sets permissions back when somebody changed them' do
      role = described_class.role_for('moderation')
      role.update_columns(permissions: UserRole::Flags::ALL, position: 5)
      expect(described_class.role_for('moderation')).to eq role
      expect(role.reload.permissions).to eq described_class.permissions_for('moderation')
      expect(role.position).to eq 10
    end

    it 'takes colour and badge from the old role of the same level' do
      (UserRole.find_by(name: 'Admin') || Fabricate(:user_role, name: 'Admin')).update!(color: '#aabbcc', highlighted: true)
      role = described_class.role_for('admin')
      expect(role.color).to eq '#aabbcc'
      expect(role).to be_highlighted
    end
  end

  describe '.sync' do
    let(:user) { ghostnode_user(sub: '42') }

    def user_get(answer)
      stub_site { |act, _b| act == 'user.get' ? { 'ok' => true }.merge(answer) : { 'ok' => true } }
    end

    it 'gives the moderation role from social.moderate' do
      user_get(base.merge('perms' => ['social.moderate']))
      expect(described_class.sync(user, fresh: true)).to eq :changed
      expect(user.reload.role.name).to eq 'GhostNode Moderation'
      expect(user.can?(:manage_reports)).to be true
      expect(user.can?(:manage_federation)).to be false
    end

    it 'follows a change of the website (admin to nothing) and writes an audit entry' do
      user_get(base.merge('level' => 'admin'))
      described_class.sync(user, fresh: true)
      expect(user.reload.role).to be_administrator
      user_get(base)
      Ghostnode::Gate.invalidate_user('42')
      expect(described_class.sync(user, fresh: true)).to eq :changed
      expect(user.reload.role_id).to be_nil
      expect(Ghostnode::AuditWorker.jobs.map { |j| j['args'].first }).to include(a_hash_including('action' => 'roles.sync', 'meta' => a_hash_including('from' => 'GhostNode Admin', 'to' => 'none')))
    end

    it 'removes a role somebody gave by hand before (GhostID accounts have no manual roles)' do
      give_role(user, Fabricate(:user_role, name: 'Moderator', permissions: UserRole::FLAGS[:manage_reports]))
      user_get(base)
      described_class.sync(user, fresh: true)
      expect(user.reload.role_id).to be_nil
    end

    it 'changes nothing when the website does not answer (the gate itself stays closed)' do
      described_class.role_for('admin').then { |r| give_role(user, r) }
      stub_request(:post, site_url).to_timeout
      expect(described_class.sync(user, fresh: true)).to eq :unreachable
      expect(user.reload.role.name).to eq 'GhostNode Admin'
    end

    it 'leaves accounts without a GhostID identity alone (emergency accounts of the owner)' do
      local = Fabricate(:user)
      owner = Fabricate(:user_role, name: 'Owner', permissions: UserRole::FLAGS[:administrator])
      local.update!(role: owner)
      expect(described_class.sync(local, fresh: true)).to eq :no_identity
      expect(local.reload.role).to eq owner
    end

    it 'leaves an emergency account alone even when it is linked to GhostID (the role the emergency access needs stays)' do
      owner = Fabricate(:user_role, name: 'Owner', permissions: UserRole::FLAGS[:administrator])
      emergency = ghostnode_user(sub: '77')
      emergency.update!(otp_required_for_login: true, otp_secret: User.generate_otp_secret)
      give_role(emergency, owner)
      stub_open_site(user: { 'twofa_ok' => false }) # a wrong answer of the website
      ClimateControl.modify(GHOSTNODE_EMERGENCY_USER_IDS: emergency.id.to_s) do
        expect(described_class.sync(emergency, fresh: true)).to eq :no_identity
        expect(emergency.reload.update(role: Fabricate(:user_role, name: 'Helper4'))).to be true
      end
      expect(emergency.reload.role.name).to eq 'Helper4'
    end

    it 'does nothing when the gate is off' do
      ClimateControl.modify(GHOSTNODE_GATE: 'false') do
        expect(described_class.sync(user, fresh: true)).to eq :no_identity
      end
    end
  end

  describe 'guards' do
    let(:user) { ghostnode_user(sub: '42') }

    it 'refuses a manual role for a GhostID account (admin page, API and console alike)' do
      role = Fabricate(:user_role, name: 'Helper', permissions: UserRole::FLAGS[:manage_reports])
      expect(user.update(role: role)).to be false
      expect(user.errors[:role_id].join).to include(I18n.t('ghostnode.roles.managed_hint'))
    end

    it 'lets accounts without GhostID get a role by hand' do
      local = Fabricate(:user)
      expect(local.update(role: Fabricate(:user_role, name: 'Helper2'))).to be true
    end

    it 'does not touch anything while the gate is off' do
      ClimateControl.modify(GHOSTNODE_GATE: 'false') do
        expect(user.update(role: Fabricate(:user_role, name: 'Helper3'))).to be true
      end
    end

    it 'does not let a managed role be created, changed or deleted by hand' do
      expect(UserRole.new(name: 'GhostNode Admin', permissions: UserRole::FLAGS[:administrator])).to_not be_valid
      expect(Fabricate(:user_role, name: 'Other').update(name: 'GhostNode Besitzerin')).to be false
      role = described_class.role_for('moderation')
      expect(role.update(permissions: UserRole::Flags::ALL)).to be false
      expect(role.reload.permissions).to eq described_class.permissions_for('moderation')
      expect(role.destroy).to be false
      expect(UserRole.exists?(role.id)).to be true
    end
  end
end
