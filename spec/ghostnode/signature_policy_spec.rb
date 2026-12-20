# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode fork, stage R2 (docs/PLAN.md section 5a.1/5a.2): documents and pins the behaviour of the unchanged
# upstream code for incoming HTTP signatures (SignedRequest) and the actor binding of the inbox pipeline
# (ActivityPub::ProcessActivityService). No GhostNode patch: these specs fail if a later upstream merge weakens a rule.
require 'rails_helper'

RSpec.describe 'Incoming signature policy' do # rubocop:disable RSpec/DescribeClass
  describe SignedRequest do
    let(:rsa) { OpenSSL::PKey::RSA.new(2048) }
    let(:keypair) { instance_double(Keypair, keypair: rsa) }
    let(:body) { '{"type":"Follow"}' }
    let(:digest) { "SHA-256=#{Digest::SHA256.base64digest(body)}" }
    let(:date) { Time.now.utc }
    let(:signed_headers) { %w((request-target) host date digest) }
    let(:http_method) { 'post' }
    let(:path) { '/inbox' }

    def build_request(date: self.date, signed_headers: self.signed_headers, body: self.body, digest: self.digest)
      headers = { 'Host' => 'social.example', 'Date' => date.httpdate, 'Digest' => digest }
      signed = signed_headers.map do |name|
        name == '(request-target)' ? "(request-target): #{http_method} #{path}" : "#{name}: #{headers[name.split('-').map(&:capitalize).join('-')]}"
      end.join("\n")
      signature = Base64.strict_encode64(rsa.sign(OpenSSL::Digest.new('SHA256'), signed))
      headers['Signature'] = %(keyId="https://remote.example/actor#main-key",algorithm="rsa-sha256",headers="#{signed_headers.join(' ')}",signature="#{signature}")

      # Request double with the surface SignedRequest::HttpSignature uses
      headers = headers.merge('signature-input' => nil)
      instance_double(ActionDispatch::Request).tap do |request|
        header_hash = headers.compact
        allow(request).to receive_messages(headers: header_hash, get?: http_method == 'get', post?: http_method == 'post', method: http_method.upcase, original_fullpath: path, path: path, raw_post: body)
      end
    end

    it 'accepts a correctly signed POST (request-target, host, date, digest)' do
      expect(described_class.new(build_request)).to be_verified(keypair)
    end

    it 'exposes the keyId so the controller can bind the key to its actor' do
      expect(described_class.new(build_request).key_id).to eq 'https://remote.example/actor#main-key'
    end

    it 'rejects a Date older than 5 minutes plus 1 hour clock skew (tighter than the 12 h cap of section 5a.1)' do
      request = build_request(date: 2.hours.ago)
      expect { described_class.new(request).verified?(keypair) }.to raise_error(Mastodon::SignatureVerificationError, /time window/)
    end

    it 'accepts a Date within the clock skew in the past' do
      expect(described_class.new(build_request(date: 30.minutes.ago))).to be_verified(keypair)
    end

    it 'rejects a Date more than 1 hour in the future' do
      request = build_request(date: 2.hours.from_now)
      expect { described_class.new(request).verified?(keypair) }.to raise_error(Mastodon::SignatureVerificationError, /time window/)
    end

    it 'rejects a POST whose signature does not cover the Digest header' do
      request = build_request(signed_headers: %w((request-target) host date))
      expect { described_class.new(request).verified?(keypair) }.to raise_error(Mastodon::SignatureVerificationError, /Digest/)
    end

    it 'rejects a signature that does not cover Date' do
      request = build_request(signed_headers: %w((request-target) host digest))
      expect { described_class.new(request).verified?(keypair) }.to raise_error(Mastodon::SignatureVerificationError, /Date/)
    end

    it 'rejects a body that does not match the signed Digest' do
      request = build_request(body: '{"type":"Delete"}', digest: digest)
      allow(request).to receive(:raw_post).and_return('{"type":"Delete"}')
      expect { described_class.new(request).verified?(keypair) }.to raise_error(Mastodon::SignatureVerificationError, /Digest/)
    end

    it 'rejects a signature made with another key' do
      other = instance_double(Keypair, keypair: OpenSSL::PKey::RSA.new(2048))
      expect(described_class.new(build_request)).to_not be_verified(other)
    end

    # KNOWN GAP versus section 5a.1 (documented in docs/hardening-r2.md, not patched because stock Mastodon peers
    # accept/send it): `host` is only required for GET. Replay protection for POST rests on the 5 min window + digest.
    it 'documents: a POST without a signed Host header is still accepted' do
      request = build_request(signed_headers: %w((request-target) date digest))
      expect(described_class.new(request)).to be_verified(keypair)
    end
  end

  describe ActivityPub::ProcessActivityService do
    let(:signer) { Fabricate(:account, domain: 'remote.example', uri: 'https://remote.example/users/alice', protocol: :activitypub) }

    before do
      allow(ActivityPub::Activity).to receive(:factory)
      allow(ActivityPub::LinkedDataSignature).to receive(:new).and_return(instance_double(ActivityPub::LinkedDataSignature, verify_actor!: nil))
    end

    def payload(actor)
      { '@context' => 'https://www.w3.org/ns/activitystreams', 'id' => 'https://remote.example/activities/1', 'type' => 'Follow', 'actor' => actor, 'object' => 'https://social.example/users/bob' }.to_json
    end

    it 'processes an activity whose actor is the owner of the signing key' do
      described_class.new.call(payload(signer.uri), signer)
      expect(ActivityPub::Activity).to have_received(:factory)
    end

    it 'does not process an activity claiming another actor without a valid forwarded proof' do
      described_class.new.call(payload('https://victim.example/users/bob'), signer)
      expect(ActivityPub::Activity).to_not have_received(:factory)
    end

    it 'does not process an activity from a local actor id sent by a remote signer' do
      local = Fabricate(:account)
      described_class.new.call(payload(ActivityPub::TagManager.instance.uri_for(local)), signer)
      expect(ActivityPub::Activity).to_not have_received(:factory)
    end
  end

  describe 'inbox body limit' do
    it 'is 1 MB' do
      expect(ActivityPub::Activity::MAX_JSON_SIZE).to eq 1.megabyte
    end
  end
end
