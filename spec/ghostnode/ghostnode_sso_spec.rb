# frozen_string_literal: true

require 'rails_helper'

# GhostNode fork: one-click sign-in through GhostNode and user names from GhostNode.
RSpec.describe GhostnodeSso do
  describe '.one_click?' do
    around do |example|
      ClimateControl.modify(env) { example.run }
    end

    before { allow(Devise).to receive(:omniauth_providers).and_return([:openid_connect]) }

    context 'with ONE_CLICK_SSO_LOGIN and GHOSTNODE_ONE_CLICK_SSO, password login kept' do
      let(:env) { { ONE_CLICK_SSO_LOGIN: 'true', GHOSTNODE_ONE_CLICK_SSO: 'true', OMNIAUTH_ONLY: 'false' } }

      it { expect(described_class.one_click?).to be true }
    end

    context 'with the upstream combination' do
      let(:env) { { ONE_CLICK_SSO_LOGIN: 'true', OMNIAUTH_ONLY: 'true', GHOSTNODE_ONE_CLICK_SSO: nil } }

      it { expect(described_class.one_click?).to be true }
    end

    context 'without ONE_CLICK_SSO_LOGIN' do
      let(:env) { { ONE_CLICK_SSO_LOGIN: nil, GHOSTNODE_ONE_CLICK_SSO: 'true', OMNIAUTH_ONLY: 'true' } }

      it { expect(described_class.one_click?).to be false }
    end

    context 'with ONE_CLICK_SSO_LOGIN alone' do
      let(:env) { { ONE_CLICK_SSO_LOGIN: 'true', GHOSTNODE_ONE_CLICK_SSO: nil, OMNIAUTH_ONLY: nil } }

      it { expect(described_class.one_click?).to be false }
    end

    context 'with two providers' do
      let(:env) { { ONE_CLICK_SSO_LOGIN: 'true', GHOSTNODE_ONE_CLICK_SSO: 'true' } }

      before { allow(Devise).to receive(:omniauth_providers).and_return([:openid_connect, :saml]) }

      it { expect(described_class.one_click?).to be false }
    end
  end

  describe 'accounts created through GhostNode' do
    before do
      strategy = Struct.new(:security).new(nil)
      allow(Devise).to receive(:omniauth_configs).and_return(openid_connect: Struct.new(:strategy).new(strategy))
    end

    def auth_for(uid:, nickname:, email: "#{uid}@example.com")
      OmniAuth::AuthHash.new(
        provider: 'openid_connect',
        uid: uid,
        info: { nickname: nickname, name: 'Display', email: email, verified: true }
      )
    end

    it 'uses the GhostNode user name instead of the numeric subject id' do
      user = User.find_for_omniauth(auth_for(uid: '8', nickname: 'GhostNodeBot'))

      expect(user.account.username).to eq 'GhostNodeBot'
      expect(Identity.find_by(provider: 'openid_connect', uid: '8').user).to eq user
    end

    it 'falls back to the subject id when the name is empty after cleaning' do
      user = User.find_for_omniauth(auth_for(uid: '42', nickname: '!!!'))

      expect(user.account.username).to eq '42'
    end

    it 'never gives a person a club_ name (reserved for the club service accounts of stage R7)' do
      expect(User.find_for_omniauth(auth_for(uid: '44', nickname: 'club_night_owls')).account.username).to eq '44'
      expect(User.find_for_omniauth(auth_for(uid: '45', nickname: 'Club')).account.username).to eq '45'
      expect(User.find_for_omniauth(auth_for(uid: '46', nickname: 'clubber')).account.username).to eq 'clubber'
    end

    it 'falls back to the subject id for a blocked user name' do
      Fabricate(:username_block, username: 'ghostblock', exact: true, allow_with_approval: false)
      user = User.find_for_omniauth(auth_for(uid: '43', nickname: 'ghostblock'))

      expect(user.account.username).to eq '43'
    end

    it 'adds a suffix when the name is taken' do
      Fabricate(:account, username: 'loona')
      user = User.find_for_omniauth(auth_for(uid: '44', nickname: 'loona'))

      expect(user.account.username).to eq 'loona_1'
    end

    # GhostNode R2: user names are unique case-insensitively, a GhostID name differing only in case must not break sign-in
    it 'adds a suffix when the name is taken in another letter case' do
      Fabricate(:account, username: 'natsuki')
      user = User.find_for_omniauth(auth_for(uid: '46', nickname: 'Natsuki'))

      expect(user.account.username).to eq 'Natsuki_1'
    end

    # GhostNode R2 review: the suffix keeps the name within the 30-character limit
    it 'shortens a 30-character name so the suffix still fits' do
      long = 'a' * Account::USERNAME_LENGTH_LIMIT
      Fabricate(:account, username: long)
      user = User.find_for_omniauth(auth_for(uid: '47', nickname: long.upcase))

      expect(user.account.username).to eq "#{'A' * (Account::USERNAME_LENGTH_LIMIT - 2)}_1"
      expect(user.account.username.length).to eq Account::USERNAME_LENGTH_LIMIT
    end

    # GhostNode R2 review: a name collision never signs the GhostID user into the existing local account,
    # not even when the e-mail matches (ALLOW_UNSAFE_AUTH_PROVIDER_REATTACH stays unset)
    it 'never signs into an existing local account with the same name and e-mail' do
      existing = Fabricate(:user, email: '48@example.com', account_attributes: { username: 'natsuki' })

      expect { User.find_for_omniauth(auth_for(uid: '48', nickname: 'Natsuki')) }.to raise_error(ActiveRecord::RecordInvalid)
      expect(Identity.where(user_id: existing.id)).to be_empty
    end

    it 'gives a colliding GhostID user an own account, never the existing one' do
      existing = Fabricate(:user, account_attributes: { username: 'natsuki' })
      user = User.find_for_omniauth(auth_for(uid: '49', nickname: 'natsuki'))

      expect(user).to_not eq existing
      expect(user.account).to_not eq existing.account
      expect(Identity.find_by(provider: 'openid_connect', uid: '49').user).to eq user
    end

    it 'signs an existing identity in without renaming it' do
      first = User.find_for_omniauth(auth_for(uid: '45', nickname: 'first'))
      again = User.find_for_omniauth(auth_for(uid: '45', nickname: 'renamed'))

      expect(again).to eq first
      expect(again.account.username).to eq 'first'
    end
  end
end
