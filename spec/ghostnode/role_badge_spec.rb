# frozen_string_literal: true

# GhostNode fork: custom badge emoji for roles.
require 'rails_helper'

RSpec.describe 'GhostNode role badge' do # rubocop:disable RSpec/DescribeClass
  describe UserRole do
    before { Fabricate(:custom_emoji, shortcode: 'gn_owner') }

    it 'accepts a local enabled emoji' do
      expect(Fabricate.build(:user_role, ghostnode_badge_shortcode: 'gn_owner')).to be_valid
    end

    it 'strips surrounding colons and blanks to nil' do
      role = Fabricate.build(:user_role, ghostnode_badge_shortcode: ':gn_owner:')
      role.valid?
      expect(role.ghostnode_badge_shortcode).to eq 'gn_owner'

      role = Fabricate.build(:user_role, ghostnode_badge_shortcode: '  ')
      expect(role).to be_valid
      expect(role.ghostnode_badge_shortcode).to be_nil
    end

    it 'rejects unknown, remote, disabled and malformed shortcodes' do
      Fabricate(:custom_emoji, shortcode: 'gn_remote', domain: 'example.org')
      Fabricate(:custom_emoji, shortcode: 'gn_off', disabled: true)

      %w(nope gn_remote gn_off a<b).each do |code|
        role = Fabricate.build(:user_role, ghostnode_badge_shortcode: code)
        expect(role).to_not be_valid, code
        expect(role.errors[:ghostnode_badge_shortcode]).to be_present
      end
    end
  end

  describe REST::RoleSerializer do
    subject { serialized_record_json(role, described_class) }

    let(:role) { Fabricate(:user_role, ghostnode_badge_shortcode: shortcode) }
    let(:shortcode) { nil }

    it 'has no badge_url by default' do
      expect(subject).to include('badge_url' => nil)
    end

    context 'with a badge emoji' do
      let(:shortcode) { 'gn_owner' }

      before { Fabricate(:custom_emoji, shortcode: 'gn_owner') }

      it 'returns the absolute static image URL' do
        expect(subject['badge_url']).to match(%r{\Ahttps?://.+})
      end
    end
  end

  describe 'PUT /admin/roles/:id', type: :request do
    let(:role) { Fabricate(:user_role) }

    before do
      Fabricate(:custom_emoji, shortcode: 'gn_owner')
      sign_in Fabricate(:admin_user)
    end

    it 'sets and clears the badge' do
      put admin_role_path(role), params: { user_role: { ghostnode_badge_shortcode: ':gn_owner:' } }
      expect(response).to redirect_to(admin_roles_path)
      expect(role.reload.ghostnode_badge_shortcode).to eq 'gn_owner'

      put admin_role_path(role), params: { user_role: { ghostnode_badge_shortcode: '' } }
      expect(role.reload.ghostnode_badge_shortcode).to be_nil
    end

    it 'rejects an unknown emoji' do
      put admin_role_path(role), params: { user_role: { ghostnode_badge_shortcode: 'nope' } }
      expect(role.reload.ghostnode_badge_shortcode).to be_nil
    end

    it 'shows the select in the edit form' do
      get edit_admin_role_path(role)
      expect(response.body).to include('user_role[ghostnode_badge_shortcode]')
    end
  end
end
