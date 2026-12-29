# frozen_string_literal: true

require 'json'
require 'spec_helper'
require 'wc3_protocol/server_info'
require_relative 'support/mock_wc3_server'

RSpec.describe Wc3Protocol::ServerInfo do
  let(:sender_info) { ['AF_INET', 54_000, 'host.local', '192.168.178.42'] }
  let(:packet) do
    Wc3TestPackets.build_game_info_packet(
      game_id: 5,
      game_name: 'DotA 6.83d',
      number_of_slots: 10,
      player_slots: 4,
      non_computer_slots: 9,
      uptime_seconds: 99,
      game_port: 6113
    )
  end
  let(:message) { Wc3Protocol::Message.new(raw_msg: packet, raw_sender_info: sender_info) }
  let(:info) { described_class.new(message) }

  it 'exposes both legacy and extended attributes' do
    expect(info.name).to eq('DotA 6.83d')
    expect(info.taken_slots).to eq(5)
    expect(info.max_slots).to eq(10)
    expect(info.remaining_slots).to eq(5)
    expect(info.player_slots).to eq(4)
    expect(info.computer_or_closed_slots).to eq(1)
    expect(info.map_name).to eq('(4)Tanaris.w3x')
    expect(info.map_path).to eq('Maps\\Download\\(4)Tanaris.w3x')
    expect(info.map_width).to eq(128)
    expect(info.map_height).to eq(128)
    expect(info.map_checksum).to eq(0xDEAD_BEEF)
    expect(info.map_sha1).to eq('0123456789abcdef0123456789abcdef01234567')
    expect(info.host_name).to eq('Thrall')
    expect(info.game_id).to eq(5)
    expect(info.game_type).to eq('The Frozen Throne')
    expect(info.game_version).to eq('1.27')
    expect(info.game_flags).to eq(0x09)
    expect(info.game_settings).to eq(0x0000_0001)
    expect(info.uptime_seconds).to eq(99)
    expect(info.game_port).to eq(6113)
    expect(info.remote_address).to eq('192.168.178.42')
    expect(info.remote_port).to eq(54_000)
  end

  it 'supports to_h and to_json with optional generator arguments' do
    hash = info.to_h
    expect(hash).to include(
      'name' => 'DotA 6.83d',
      'taken_slots' => 5,
      'max_slots' => 10,
      'game_port' => 6113,
      'remote_address' => '192.168.178.42'
    )

    expect(JSON.parse(info.to_json)).to eq(hash)
    expect(JSON.pretty_generate([info])).to include("\n")
  end

  it 'supports value equality, eql?, hash, and to_s' do
    copy = described_class.new(Wc3Protocol::Message.new(raw_msg: packet, raw_sender_info: sender_info))
    other = described_class.new(
      Wc3Protocol::Message.new(raw_msg: Wc3TestPackets.build_game_info_packet(game_id: 99), raw_sender_info: sender_info)
    )

    expect(info).to eq(copy)
    expect(info).to eql(copy)
    expect(info.hash).to eq(copy.hash)
    expect(info).not_to eq(other)
    expect(info).not_to eq(info.to_h)
    expect({ info => :ok }[copy]).to eq(:ok)
    expect(info.to_s).to eq('DotA 6.83d (192.168.178.42:6113) [5/10]')

    unnamed = described_class.new(Wc3Protocol::Message.new(raw_msg: Wc3TestPackets.build_game_info_packet(game_name: '')))
    expect(unnamed.to_s).to eq('Unnamed game (unknown:6112) [3/4]')
  end

  it 'raises ArgumentError for non-Message or non-GAME_INFORMATION inputs' do
    cancelled = Wc3Protocol::Message.new(raw_msg: Wc3TestPackets.build_game_cancelled_packet)
    bnet = Wc3Protocol::Message.new(raw_msg: [0xFF, 0x30, 4].pack('CCS<'))

    expect { described_class.new(nil) }.to raise_error(ArgumentError)
    expect { described_class.new(cancelled) }.to raise_error(ArgumentError)
    expect { described_class.new(bnet) }.to raise_error(ArgumentError)
  end
end
