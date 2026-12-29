# frozen_string_literal: true

require 'spec_helper'
require 'wc3_protocol/broadcast'
require_relative 'support/mock_wc3_server'

RSpec.describe Wc3Protocol::Broadcast do
  it 'sends an exact 0x2F query, parses 0x30, ignores noise/other opcodes, keeps latest snapshot, and separates game types' do
    first_tft = Wc3TestPackets.build_game_info_packet(game_type_code: 'W3XP', game_id: 1, game_name: 'LAN Arena v1', game_port: 6112)
    updated_tft = Wc3TestPackets.build_game_info_packet(game_type_code: 'W3XP', game_id: 1, game_name: 'LAN Arena v2', game_port: 6112)
    roc_game = Wc3TestPackets.build_game_info_packet(game_type_code: 'WAR3', game_id: 1, game_name: 'ROC Match', game_port: 6112)
    server = MockWc3Server.new(
      responses: [
        'garbage',
        Wc3Protocol::Protocol.build_lan_game_query,
        Wc3TestPackets.build_game_created_packet(game_id: 1),
        Wc3TestPackets.build_players_changed_packet(game_id: 1),
        Wc3TestPackets.build_game_cancelled_packet(game_id: 1),
        first_tft,
        updated_tft,
        roc_game
      ]
    )

    games = described_class.find_games(
      port: server.port,
      broadcast_address: '127.0.0.1',
      bind_address: '127.0.0.1',
      version: '1.27a',
      game_type: :tft,
      timeout: 0.15
    )

    expect(server.received_packets.size).to eq(1)
    expect(server.received_packets.first[:data]).to eq(
      Wc3Protocol::Protocol.build_lan_game_query(version: '1.27a', game_type: :tft)
    )
    expect(games.map(&:name)).to eq(['LAN Arena v2', 'ROC Match'])
    expect(games.map(&:remote_address)).to eq(%w[127.0.0.1 127.0.0.1])
    expect(games.map(&:game_port)).to eq([6112, 6112])
  ensure
    server&.stop
  end

  it 'ignores transient UDP receive errors without dropping subsequent valid responses' do
    game_packet = Wc3TestPackets.build_game_info_packet(game_id: 3, game_name: 'After ICMP')
    sender = ['AF_INET', 6112, '127.0.0.1', '127.0.0.1']
    fake_socket = instance_double(UDPSocket, closed?: false)
    responses = [Errno::ECONNRESET, Errno::EMSGSIZE, Errno::ECONNREFUSED, [game_packet, sender], :wait_readable]

    allow(UDPSocket).to receive(:new).with(Socket::AF_INET).and_return(fake_socket)
    allow(IO).to receive(:select).and_return([[fake_socket]], nil)
    allow(fake_socket).to receive(:setsockopt)
    allow(fake_socket).to receive(:bind)
    allow(fake_socket).to receive(:send)
    allow(fake_socket).to receive(:close)
    allow(fake_socket).to receive(:recvfrom_nonblock) do
      item = responses.shift
      raise item if item.is_a?(Class) && item < Exception

      item || :wait_readable
    end

    games = described_class.find_games(broadcast_address: '127.0.0.1', bind_address: '127.0.0.1', bind_port: 12_345, timeout: 0.2)

    expect(games.map(&:name)).to eq(['After ICMP'])
    expect(fake_socket).to have_received(:setsockopt).with(Socket::SOL_SOCKET, Socket::SO_REUSEADDR, true)
    expect(fake_socket).to have_received(:close).once
  end

  it 'returns an empty array cleanly on timeout when no host responds' do
    silent_socket = UDPSocket.new(Socket::AF_INET)
    silent_socket.bind('127.0.0.1', 0)
    target_port = silent_socket.addr[1]

    games = described_class.find_games(
      port: target_port,
      broadcast_address: '127.0.0.1',
      bind_address: '127.0.0.1',
      timeout: 0.08
    )

    expect(games).to eq([])
  ensure
    silent_socket&.close
  end

  it 'supports concurrent calls safely without shared socket state' do
    server1 = MockWc3Server.new(responses: [Wc3TestPackets.build_game_info_packet(game_id: 1, game_name: 'Host One')])
    server2 = MockWc3Server.new(responses: [Wc3TestPackets.build_game_info_packet(game_id: 2, game_name: 'Host Two')])

    t1 = Thread.new do
      described_class.find_games(port: server1.port, broadcast_address: '127.0.0.1', bind_address: '127.0.0.1', timeout: 0.15)
    end
    t2 = Thread.new do
      described_class.find_games(port: server2.port, broadcast_address: '127.0.0.1', bind_address: '127.0.0.1', timeout: 0.15)
    end

    expect(t1.value.map(&:name)).to eq(['Host One'])
    expect(t2.value.map(&:name)).to eq(['Host Two'])
  ensure
    server1&.stop
    server2&.stop
  end

  it 'closes the UDP socket even when send raises an error' do
    fake_socket = instance_double(UDPSocket, closed?: false)
    allow(UDPSocket).to receive(:new).with(Socket::AF_INET).and_return(fake_socket)
    allow(fake_socket).to receive(:setsockopt)
    allow(fake_socket).to receive(:bind)
    allow(fake_socket).to receive(:send).and_raise(Errno::ENETUNREACH, 'unreachable')
    allow(fake_socket).to receive(:close)

    expect do
      described_class.find_games(broadcast_address: '127.0.0.1', bind_address: '127.0.0.1', timeout: 0.05)
    end.to raise_error(Errno::ENETUNREACH)

    expect(fake_socket).to have_received(:close).once
  end

  it 'discovers all default versions and game types on one socket when called without filters' do
    hosted = {
      ['W3XP', '1.27'] => Wc3TestPackets.build_game_info_packet(game_type_code: 'W3XP', version: 27, game_id: 1, game_name: 'TFT 1.27'),
      ['WAR3', '1.29'] => Wc3TestPackets.build_game_info_packet(game_type_code: 'WAR3', version: 29, game_id: 1, game_name: 'ROC 1.29'),
      ['W3XP', '1.31'] => Wc3TestPackets.build_game_info_packet(game_type_code: 'W3XP', version: 31, game_id: 1, game_name: 'TFT 1.31')
    }
    server = MockWc3Server.new(
      respond: lambda do |data, _sender|
        query = Wc3Protocol::Message.new(raw_msg: data)
        hosted[[query.game_type_code, query.game_version]]
      end
    )

    games = described_class.find_games(
      port: server.port,
      broadcast_address: '127.0.0.1',
      bind_address: '127.0.0.1',
      timeout: 0.2
    )

    expect(server.received_packets.size).to eq(20)
    expect(server.received_packets.map { |p| p[:data] }.uniq.size).to eq(20)
    expect(games.map(&:name)).to contain_exactly('TFT 1.27', 'ROC 1.29', 'TFT 1.31')
  ensure
    server&.stop
  end

  it 'supports Array, Integer/String Range, and :all/"all" values with query deduplication' do
    server = MockWc3Server.new(responses: [])

    described_class.find_games(
      port: server.port,
      broadcast_address: '127.0.0.1',
      bind_address: '127.0.0.1',
      version: ['1.27', '1.27a', 27],
      game_type: ['TFT', :tft, 'W3XP'],
      timeout: 0.05
    )
    expect(server.received_packets.map { |p| p[:data] }).to eq([
      Wc3Protocol::Protocol.build_lan_game_query(version: '1.27', game_type: 'TFT')
    ])

    server.stop
    server = MockWc3Server.new(responses: [])
    described_class.find_games(
      port: server.port,
      broadcast_address: '127.0.0.1',
      bind_address: '127.0.0.1',
      version: 27..29,
      game_type: :all,
      timeout: 0.05
    )
    expect(server.received_packets.size).to eq(6)

    server.stop
    server = MockWc3Server.new(responses: [])
    described_class.find_games(
      port: server.port,
      broadcast_address: '127.0.0.1',
      bind_address: '127.0.0.1',
      version: '1.27'..'1.29',
      game_type: 'all',
      timeout: 0.05
    )
    expect(server.received_packets.size).to eq(6)

    server.stop
    server = MockWc3Server.new(responses: [])
    described_class.find_games(
      port: server.port,
      broadcast_address: '127.0.0.1',
      bind_address: '127.0.0.1',
      version: :all,
      game_type: 'ROC',
      timeout: 0.05
    )
    expect(server.received_packets.size).to eq(Wc3Protocol::Protocol::DEFAULT_VERSIONS.size)
  ensure
    server&.stop
  end

  it 'keeps distinct game_version entries separate during response deduplication' do
    v27 = Wc3TestPackets.build_game_info_packet(game_type_code: 'W3XP', version: 27, game_id: 1, game_name: 'Match 1.27', game_port: 6112)
    v28 = Wc3TestPackets.build_game_info_packet(game_type_code: 'W3XP', version: 28, game_id: 1, game_name: 'Match 1.28', game_port: 6112)
    server = MockWc3Server.new(responses: [v27, v28])

    games = described_class.find_games(
      port: server.port,
      broadcast_address: '127.0.0.1',
      bind_address: '127.0.0.1',
      version: '1.27',
      game_type: 'TFT',
      timeout: 0.15
    )

    expect(games.map(&:name)).to eq(['Match 1.27', 'Match 1.28'])
    expect(games.map(&:game_version)).to eq(%w[1.27 1.28])
  ensure
    server&.stop
  end

  it 'validates arguments strictly' do
    expect { described_class.find_games(port: 0) }.to raise_error(ArgumentError)
    expect { described_class.find_games(port: 70_000) }.to raise_error(ArgumentError)
    expect { described_class.find_games(port: '6112') }.to raise_error(ArgumentError)
    expect { described_class.find_games(bind_port: -1) }.to raise_error(ArgumentError)
    expect { described_class.find_games(bind_port: 65_536) }.to raise_error(ArgumentError)
    expect { described_class.find_games(timeout: 0) }.to raise_error(ArgumentError)
    expect { described_class.find_games(timeout: -1) }.to raise_error(ArgumentError)
    expect { described_class.find_games(timeout: Float::INFINITY) }.to raise_error(ArgumentError)
    expect { described_class.find_games(timeout: Float::NAN) }.to raise_error(ArgumentError)
    expect { described_class.find_games(timeout: Complex(1, 0)) }.to raise_error(ArgumentError)
    expect { described_class.find_games(broadcast_address: '') }.to raise_error(ArgumentError)
    expect { described_class.find_games(broadcast_address: '   ') }.to raise_error(ArgumentError)
    expect { described_class.find_games(bind_address: "127.0.0.1\n") }.to raise_error(ArgumentError)
    expect { described_class.find_games(bind_address: "127.0.0.1\t") }.to raise_error(ArgumentError)
    expect { described_class.find_games(game_type: 'INVALID') }.to raise_error(ArgumentError)
    expect { described_class.find_games(game_type: []) }.to raise_error(ArgumentError)
    expect { described_class.find_games(game_type: :unknown) }.to raise_error(ArgumentError)
    expect { described_class.find_games(game_type: %w[TFT BAD]) }.to raise_error(ArgumentError)
    expect { described_class.find_games(version: 'bad') }.to raise_error(ArgumentError)
    expect { described_class.find_games(version: []) }.to raise_error(ArgumentError)
    expect { described_class.find_games(version: 31..27) }.to raise_error(ArgumentError)
    expect { described_class.find_games(version: (27..)) }.to raise_error(ArgumentError)
    expect { described_class.find_games(version: (..31)) }.to raise_error(ArgumentError)
    expect { described_class.find_games(version: 27.0..28.0) }.to raise_error(ArgumentError)
    expect { described_class.find_games(version: :unknown) }.to raise_error(ArgumentError)
  end
end
