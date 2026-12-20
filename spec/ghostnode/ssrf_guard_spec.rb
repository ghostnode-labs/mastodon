# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode fork, stage R2 (docs/PLAN.md section 5a.3): the outgoing-request guard (Request::Socket + PrivateAddressCheck).
# Fully mocked: no real DNS, only a local TCP server on 127.0.0.1 (explicitly allowed for the redirect tests).
require 'rails_helper'

RSpec.describe 'SSRF guard' do # rubocop:disable RSpec/DescribeClass
  describe PrivateAddressCheck do
    let(:blocked) do
      %w(
        127.0.0.1 10.1.2.3 172.16.0.1 172.31.255.255 192.168.1.1 169.254.169.254 0.0.0.0 0.1.2.3 100.64.0.1 100.127.255.255
        192.0.0.1 192.0.2.1 198.18.0.1 198.51.100.1 203.0.113.1 224.0.0.1 240.0.0.1 255.255.255.255
        ::1 :: ::ffff:127.0.0.1 ::ffff:10.0.0.1 ::ffff:169.254.169.254 ::ffff:7f00:1 ::127.0.0.1 ::7f00:1
        ::ffff:0:127.0.0.1 ::ffff:0:7f00:1 64:ff9b::7f00:1 64:ff9b::a00:1 64:ff9b:1::1
        2002:7f00:1:: 2002:a00:1:: 2001:0:4136:e378:8000:63bf:3fff:fdd2 2001:db8::1 100::1
        fc00::1 fd12:3456::1 fe80::1 fec0::1 ff02::1 5f00::1 2001:2::1 100:0:0:1::1
      )
    end

    it 'treats loopback, private, link-local, CGNAT, reserved and IPv4-embedding IPv6 addresses as private' do
      expect(blocked).to all(satisfy { |addr| described_class.private_address?(IPAddr.new(addr)) })
    end

    it 'lets ordinary public addresses through' do
      # includes neighbours of the GhostNode ranges (2001:3::/32 AMT and 2001:4860::/32 are global unicast)
      %w(93.184.216.34 8.8.8.8 1.1.1.1 2606:4700::1111 2a00:1450:4001::1 2001:3::1 2001:4860:4860::8888 2a01:4f8::1).each do |addr|
        expect(described_class.private_address?(IPAddr.new(addr))).to be(false), "#{addr} should be public"
      end
    end
  end

  describe Request::Socket do
    let(:resolver) { instance_double(Resolv) }
    let(:calls) { [] }

    before do
      allow(Resolv).to receive(:new).and_return(resolver)
      allow(resolver).to receive(:getaddresses) do |host|
        calls << host
        answers.fetch(host)
      end
    end

    context 'when every DNS answer is private' do
      let(:answers) { { 'evil.example' => %w(10.0.0.5 ::ffff:127.0.0.1 fd00::1) } }

      it 'refuses the connection with PrivateNetworkAddressError' do
        expect { described_class.open('evil.example', 443) }.to raise_error(Mastodon::PrivateNetworkAddressError)
      end
    end

    context 'when the host is an IP literal' do
      let(:answers) { {} }

      %w(127.0.0.1 169.254.169.254 ::1 ::ffff:7f00:1 0.0.0.0).each do |literal|
        it "refuses #{literal} without any DNS lookup" do
          expect { described_class.open(literal, 80) }.to raise_error(Mastodon::PrivateNetworkAddressError)
          expect(calls).to be_empty
        end
      end

      # IPAddr rejects decimal/octal/hex spellings, they are treated as names, resolve to nothing and never reach a socket
      %w(2130706433 0x7f000001 0177.0.0.1 127.1).each do |literal|
        it "does not turn the odd spelling #{literal} into a loopback connection" do
          allow(Resolv).to receive(:new).and_return(resolver)
          allow(resolver).to receive(:getaddresses).with(literal).and_return([])
          expect { described_class.open(literal, 80) }.to raise_error(StandardError)
        end
      end
    end

    context 'with DNS rebinding (public answer first, private answer afterwards)' do
      let(:answers) { { 'rebind.example' => %w(93.184.216.34) } }
      let(:socket) { instance_double(Socket, setsockopt: nil, connect_nonblock: 0) }

      before do
        allow(Socket).to receive(:new).and_return(socket)
        allow(Socket).to receive(:pack_sockaddr_in).and_call_original
      end

      it 'resolves once per connection and connects to exactly the checked address' do
        expect(described_class.open('rebind.example', 443)).to eq socket
        expect(calls).to eq ['rebind.example']
        expect(Socket).to have_received(:pack_sockaddr_in).with(443, '93.184.216.34').once
      end

      it 'checks the answer of every new connection again' do
        described_class.open('rebind.example', 443)
        answers['rebind.example'] = %w(127.0.0.1)
        expect { described_class.open('rebind.example', 443) }.to raise_error(Mastodon::PrivateNetworkAddressError)
      end
    end

    context 'when one answer is private and one is public' do
      let(:answers) { { 'mixed.example' => %w(10.0.0.1 93.184.216.34) } }
      let(:socket) { instance_double(Socket, setsockopt: nil, connect_nonblock: 0) }

      before do
        allow(Socket).to receive(:new).and_return(socket)
        allow(Socket).to receive(:pack_sockaddr_in).and_call_original
      end

      it 'never connects to the private one' do
        described_class.open('mixed.example', 443)
        expect(Socket).to have_received(:pack_sockaddr_in).with(443, '93.184.216.34').once
        expect(Socket).to_not have_received(:pack_sockaddr_in).with(443, '10.0.0.1')
      end
    end
  end

  describe Request do
    context 'with redirects (real local TCP server, WebMock off)' do
      around do |example|
        WebMock.disable!
        previous = Rails.configuration.x.private_address_exceptions
        Rails.configuration.x.private_address_exceptions = [IPAddr.new('127.0.0.1')] # only the test server itself
        example.run
      ensure
        Rails.configuration.x.private_address_exceptions = previous
        WebMock.enable!
      end

      let(:server) { TCPServer.new('127.0.0.1', 0) }
      let(:port) { server.addr[1] }
      let(:resolver) { instance_double(Resolv) }
      let(:location) { 'http://internal.example/secret' }

      let(:thread) do
        Thread.new do
          client = server.accept
          while (line = client.gets) && line != "\r\n"; end
          client.write("HTTP/1.1 302 Found\r\nLocation: #{location}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
          client.close
        end
      end

      before do
        allow(Resolv).to receive(:new).and_return(resolver)
        allow(resolver).to receive(:getaddresses) do |host|
          { 'public.example' => %w(127.0.0.1), 'internal.example' => %w(10.0.0.5) }.fetch(host, [])
        end

        thread # start the one-shot server
      end

      after do
        thread.kill
        server.close
      end

      it 'rejects a redirect to a host that resolves to a private address' do
        expect { described_class.new(:get, "http://public.example:#{port}/").perform { nil } }
          .to raise_error(Mastodon::PrivateNetworkAddressError)
      end

      context 'when redirected to the cloud metadata address' do
        let(:location) { 'http://169.254.169.254/latest/meta-data/' }

        it 'is refused' do
          expect { described_class.new(:get, "http://public.example:#{port}/").perform { nil } }
            .to raise_error(Mastodon::PrivateNetworkAddressError)
        end
      end

      context 'when redirected to an IPv4-mapped IPv6 literal' do
        let(:location) { 'http://[::ffff:7f00:1]/' }

        it 'is refused' do
          expect { described_class.new(:get, "http://public.example:#{port}/").perform { nil } }
            .to raise_error(Mastodon::PrivateNetworkAddressError)
        end
      end
    end

    it 'limits redirects to 3 hops' do
      expect(described_class.new(:get, 'https://example.com/').instance_variable_get(:@options)).to include(follow: { max_hops: 3 })
    end
  end
end
