# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

# GhostNode fork, stage R6a: alsoKnownAs for the Move of the GhostPictures (Pixelfed) actors - strict address check, only for the mapped account.
RSpec.describe 'Ghostnode Pixelfed alias', :ghostnode, type: :request do
  around { |example| ClimateControl.modify(ghostnode_env.merge(GHOSTNODE_PIXELFED_HOST: 'pixel.example', GHOSTSOZIALS_SITE_ACTOR_HOST: 'site.example')) { example.run } }

  let(:alias_module) { Ghostnode::PixelfedImport::Alias }
  let(:user) { ghostnode_user(sub: '42') }
  let!(:account) { user.account }
  let(:actor) { 'https://pixel.example/users/alice_px' }

  def map_profile(target, label, src_id: 5) = Ghostnode::ImportMap.create!(source: 'pixelfed', kind: 'profile', src_id: src_id, target_id: target.id, label: label, created_at: Time.now.utc)

  describe 'address check' do
    it 'accepts exactly the actor address of GhostPictures' do
      expect(alias_module.actor_name(actor)).to eq 'alice_px'
      expect(alias_module.actor_name('https://pixel.example/users/a.b-c')).to eq 'a.b-c'
    end

    [
      'http://pixel.example/users/alice_px', 'https://evil.example/users/alice_px', 'https://pixel.example.evil.example/users/alice_px',
      'https://pixel.example/users/alice_px/inbox', 'https://pixel.example/users/alice_px/', 'https://pixel.example/users/alice_px?x=1',
      'https://pixel.example/users/alice_px#a', 'https://pixel.example:8443/users/alice_px', 'https://u@pixel.example/users/alice_px',
      'https://PIXEL.example/users/alice_px', 'https://pixel.example/@alice_px', 'https://pixel.example/users/', 'https://pixel.example/users/-bad',
      'https://pixel.example/users/bad name', 'https://pixel.example/users/%61lice', '', 'javascript:alert(1)', 'https://pixel.example/ap/u/alice_px'
    ].each do |bad|
      it "refuses #{bad.inspect}" do
        expect(alias_module.actor?(bad)).to be false
      end
    end

    it 'refuses non-strings and everything when no host is configured (fail closed)' do
      expect(alias_module.actor?(['https://pixel.example/users/alice_px'])).to be false
      expect(alias_module.actor?(nil)).to be false
      ClimateControl.modify(GHOSTNODE_PIXELFED_HOST: nil) { expect(alias_module.actor?(actor)).to be false }
      ClimateControl.modify(GHOSTNODE_PIXELFED_HOST: 'not a host') { expect(alias_module.actor?(actor)).to be false }
    end
  end

  describe 'on /siteapi (account.alias)' do
    before { stub_open_site }

    def send_siteapi(params)
      raw, sig, kid = site_request('account.alias', params)
      post '/siteapi', params: raw, headers: { 'CONTENT_TYPE' => 'application/json', 'X-GN-Sig' => sig, 'X-GN-Kid' => kid }
    end

    it 'lists the Pixelfed actor for the account the import mapped to it' do
      map_profile(account, 'alice_px')
      send_siteapi('sub' => '42', 'alias' => actor)
      expect(response).to have_http_status(200)
      expect(JSON.parse(response.body)).to include('ok' => true, 'linked' => true)
      expect(account.reload.also_known_as).to eq [actor]
    end

    it 'refuses an actor that the import did not map to this account' do
      map_profile(account, 'someone_else')
      send_siteapi('sub' => '42', 'alias' => actor)
      expect(response).to have_http_status(400)
      expect(JSON.parse(response.body)['error']).to eq 'alias_not_mapped'
      expect(account.reload.also_known_as).to eq []
    end

    it 'refuses an actor mapped to ANOTHER account' do
      map_profile(Fabricate(:account), 'alice_px')
      send_siteapi('sub' => '42', 'alias' => actor)
      expect(response).to have_http_status(400)
      expect(account.reload.also_known_as).to eq []
    end

    it 'refuses a wrong host and a wrong path' do
      map_profile(account, 'alice_px')
      send_siteapi('sub' => '42', 'alias' => 'https://evil.example/users/alice_px')
      expect(JSON.parse(response.body)['error']).to eq 'bad_alias'
      send_siteapi('sub' => '42', 'alias' => 'https://pixel.example/users/alice_px/followers')
      expect(JSON.parse(response.body)['error']).to eq 'bad_alias'
    end

    it 'removes the alias and keeps the website alias and others' do
      map_profile(account, 'alice_px')
      account.update!(also_known_as: [actor, 'https://site.example/ap/u/natsuki'])
      send_siteapi('sub' => '42', 'alias' => actor, 'op' => 'remove')
      expect(account.reload.also_known_as).to eq ['https://site.example/ap/u/natsuki']
    end

    it 'still accepts the website actor address (R6b unchanged)' do
      send_siteapi('sub' => '42', 'alias' => 'https://site.example/ap/u/natsuki')
      expect(JSON.parse(response.body)['linked']).to be true
    end
  end

  describe 'rake helper Runner.aliases' do
    it 'sets and removes the actors of mapped accounts, touches nothing else, and a dry run changes nothing' do
      map_profile(account, 'alice_px')
      other = Fabricate(:account)
      other.update!(also_known_as: ['https://old.example/users/x'])
      out = StringIO.new
      Ghostnode::PixelfedImport::Runner.aliases(:set, dry_run: true, out: out)
      expect(account.reload.also_known_as).to eq []
      expect(Ghostnode::PixelfedImport::Runner.aliases(:set, out: out)).to eq 1
      expect(account.reload.also_known_as).to eq [actor]
      expect(Ghostnode::PixelfedImport::Runner.aliases(:set, out: out)).to eq 0
      expect(other.reload.also_known_as).to eq ['https://old.example/users/x']
      expect(Ghostnode::PixelfedImport::Runner.aliases(:remove, out: out)).to eq 1
      expect(account.reload.also_known_as).to eq []
    end

    it 'is refused without a configured host' do
      ClimateControl.modify(GHOSTNODE_PIXELFED_HOST: nil) do
        expect { Ghostnode::PixelfedImport::Runner.aliases(:set, out: StringIO.new) }.to raise_error(Ghostnode::PixelfedImport::ConfigError)
      end
    end

    it 'publishes the alias in the actor document (what the remote server checks before it accepts the Move)' do
      map_profile(account, 'alice_px')
      Ghostnode::PixelfedImport::Runner.aliases(:set, out: StringIO.new)
      json = ActiveModelSerializers::SerializableResource.new(account.reload, serializer: ActivityPub::ActorSerializer, adapter: ActivityPub::Adapter).as_json
      expect(json[:alsoKnownAs]).to eq [actor]
    end
  end
end
