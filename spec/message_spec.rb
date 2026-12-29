# frozen_string_literal: true

require 'open3'
require 'spec_helper'
require 'wc3_protocol/message'
require_relative 'support/mock_wc3_server'

RSpec.describe Wc3Protocol::Message do
  let(:sender_info) { ['AF_INET', 54_321, '192.168.178.20', '192.168.178.20'] }

  it 'can be required standalone without loading broadcast.rb or stringio' do
    lib_path = File.expand_path('../lib', __dir__)
    stdout, stderr, status = Open3.capture3(
      RbConfig.ruby, '-I', lib_path, '-e',
      "require 'wc3_protocol/message'; p defined?(Wc3Protocol::Message)"
    )

    expect(status.success?).to be(true), "stderr: #{stderr}"
    expect(stdout.strip).to eq('"constant"')
  end

  describe 'LAN/Battle.net detection and header parsing' do
    it 'identifies LAN packets (0xF7) correctly' do
      query = Wc3Protocol::Protocol.build_lan_game_query(version: '1.27', game_type: 'TFT', game_id: 3)
      msg = described_class.new(raw_msg: query, raw_sender_info: sender_info)

      expect(msg.lan?).to be(true)
      expect(msg.battle_net?).to be(false)
      expect(msg.raw_magic_byte).to eq('f7')
      expect(msg.magic_byte).to eq('LAN')
      expect(msg.op_code).to eq('2f')
      expect(msg.op_code_name).to eq(:LAN_GAME_QUERY)
      expect(msg.packet_size).to eq(16)
      expect(msg.game_type_code).to eq('W3XP')
      expect(msg.game_type).to eq('The Frozen Throne')
      expect(msg.game_version).to eq('1.27')
      expect(msg.game_id).to eq(3)
      expect(msg.raw_bytes_hex.first(4)).to eq(%w[f7 2f 10 00])
      expect(msg.sender_ip_address).to eq('192.168.178.20')
      expect(msg.sender_port).to eq(54_321)
    end

    it 'identifies Battle.net packets (0xFF) without parsing LAN bodies' do
      packet = [0xFF, 0x30, 8, 1, 2, 3, 4].pack('CCS<CCCC')
      msg = described_class.new(raw_msg: packet)

      expect(msg.battle_net?).to be(true)
      expect(msg.lan?).to be(false)
      expect(msg.raw_magic_byte).to eq('ff')
      expect(msg.magic_byte).to eq('BATTLE_NET')
      expect(msg.game_name).to be_nil
    end

    it 'reports neither lan? nor battle_net? for unknown magic bytes' do
      packet = [0xAA, 0x01, 4].pack('CCS<')
      msg = described_class.new(raw_msg: packet)

      expect(msg.lan?).to be(false)
      expect(msg.battle_net?).to be(false)
      expect(msg.raw_magic_byte).to eq('aa')
      expect(msg.magic_byte).to be_nil
    end

    it 'zero-pads opcodes below 0x10 and writes nothing to stdout for unknown opcodes' do
      low_op = [0xF7, 0x0A, 4].pack('CCS<')
      msg = described_class.new(raw_msg: low_op)
      expect(msg.op_code).to eq('0a')
      expect(msg.op_code_name).to eq(:HOST_STARTED_GAME)

      unknown_op = [0xF7, 0xFE, 4].pack('CCS<')
      expect do
        unknown = described_class.new(raw_msg: unknown_op)
        expect(unknown.op_code).to eq('fe')
        expect(unknown.op_code_name).to be_nil
      end.not_to output.to_stdout
    end
  end

  describe 'LAN 0x30 GAME_INFORMATION parsing' do
    it 'parses all fields including UTF-8 strings, password, StatString, SHA-1, and slot math' do
      sha1_hex = 'aabbccddeeff00112233445566778899aabbccdd'
      stat = Wc3TestPackets.build_stat_string(
        game_settings: 0x0000_0042,
        map_width: 192,
        map_height: 160,
        map_checksum: 0x1234_5678,
        map_path: 'Maps\\FrozenThrone\\(4)Tänaris.w3x',
        host_name: 'Thrall_Ö',
        map_sha1_hex: sha1_hex
      )
      packet = Wc3TestPackets.build_game_info_packet(
        game_type_code: 'WAR3',
        version: 27,
        game_id: 9,
        tick_counts_ms: 98_765,
        game_name: 'Äpic LAN Match',
        game_password: 'secret',
        decoded_stat: stat,
        number_of_slots: 8,
        game_flags: 0x09,
        player_slots: 3,
        non_computer_slots: 6,
        uptime_seconds: 120,
        game_port: 6115
      )

      msg = described_class.new(raw_msg: packet, raw_sender_info: sender_info)

      expect(msg.game_type_code).to eq('WAR3')
      expect(msg.game_type).to eq('Reign of Chaos')
      expect(msg.game_version).to eq('1.27')
      expect(msg.game_id).to eq(9)
      expect(msg.tick_counts_ms).to eq(98_765)
      expect(msg.game_name).to eq('Äpic LAN Match')
      expect(msg.game_name.encoding).to eq(Encoding::UTF_8)
      expect(msg.game_password).to eq('secret')
      expect(msg.game_settings).to eq(0x0000_0042)
      expect(msg.game_map_width).to eq(192)
      expect(msg.game_map_height).to eq(160)
      expect(msg.game_map_checksum).to eq(0x1234_5678)
      expect(msg.game_map_path).to eq('Maps\\FrozenThrone\\(4)Tänaris.w3x')
      expect(msg.game_map_name).to eq('(4)Tänaris.w3x')
      expect(msg.game_map_name.encoding).to eq(Encoding::UTF_8)
      expect(msg.game_host_name).to eq('Thrall_Ö')
      expect(msg.game_map_sha1).to eq(sha1_hex)
      expect(msg.game_number_of_slots).to eq(8)
      expect(msg.game_flags).to eq(0x09)
      expect(msg.game_player_slots).to eq(3)
      expect(msg.game_non_computer_slots).to eq(6)
      expect(msg.game_computer_or_closed_slots).to eq(2)
      expect(msg.game_filled_slots).to eq(5)
      expect(msg.game_remaining_slots).to eq(3)
      expect(msg.game_uptime_seconds).to eq(120)
      expect(msg.game_port).to eq(6115)
    end

    it 'handles empty map paths, slash separators, and StatStrings without SHA-1 or host' do
      empty_map_stat = Wc3TestPackets.build_stat_string(map_path: '', include_host: true, include_sha1: false)
      msg_empty = described_class.new(raw_msg: Wc3TestPackets.build_game_info_packet(decoded_stat: empty_map_stat))
      expect(msg_empty.game_map_path).to eq('')
      expect(msg_empty.game_map_name).to eq('')
      expect(msg_empty.game_host_name).to eq('Thrall')
      expect(msg_empty.game_map_sha1).to be_nil

      slash_stat = Wc3TestPackets.build_stat_string(map_path: 'Maps/Custom/Arena.w3x', include_host: false)
      msg_slash = described_class.new(raw_msg: Wc3TestPackets.build_game_info_packet(decoded_stat: slash_stat))
      expect(msg_slash.game_map_name).to eq('Arena.w3x')
      expect(msg_slash.game_host_name).to be_nil
      expect(msg_slash.game_map_sha1).to be_nil
    end

    it 'scrubs invalid UTF-8 bytes and handles unknown game_type_code and missing SHA-1 marker' do
      bad_utf8_stat = Wc3TestPackets.build_stat_string(map_path: "Maps\\\xFF\xFE.w3x", include_host: true, include_sha1: true)
      bad_utf8_stat.setbyte(bad_utf8_stat.bytesize - 21, 1) # non-zero marker before SHA-1
      packet = Wc3TestPackets.build_game_info_packet(
        game_type_code: 'XXXX',
        game_name: "Bad\xFFName",
        decoded_stat: bad_utf8_stat
      )

      msg = described_class.new(raw_msg: packet)
      expect(msg.game_type).to be_nil
      expect(msg.game_name).to be_valid_encoding
      expect(msg.game_name).to include('')
      expect(msg.game_map_name).to be_valid_encoding
      expect(msg.game_map_sha1).to be_nil
    end
  end

  describe 'other LAN UDP packets (0x31, 0x32, 0x33)' do
    it 'parses 0x31 GAME_CREATED' do
      msg = described_class.new(raw_msg: Wc3TestPackets.build_game_created_packet(game_type_code: 'W3XP', version: 27, game_id: 11))
      expect(msg.op_code_name).to eq(:GAME_CREATED)
      expect(msg.game_type).to eq('The Frozen Throne')
      expect(msg.game_version).to eq('1.27')
      expect(msg.game_id).to eq(11)
    end

    it 'parses 0x32 PLAYERS_CHANGED' do
      msg = described_class.new(raw_msg: Wc3TestPackets.build_players_changed_packet(game_id: 11, filled_slots: 5, total_slots: 12))
      expect(msg.op_code_name).to eq(:PLAYERS_CHANGED)
      expect(msg.game_id).to eq(11)
      expect(msg.game_filled_slots).to eq(5)
      expect(msg.game_number_of_slots).to eq(12)
      expect(msg.game_remaining_slots).to eq(7)
    end

    it 'parses 0x33 GAME_CANCELLED' do
      msg = described_class.new(raw_msg: Wc3TestPackets.build_game_cancelled_packet(game_id: 11))
      expect(msg.op_code_name).to eq(:GAME_CANCELLED)
      expect(msg.game_id).to eq(11)
    end
  end

  describe 'validation and error handling' do
    it 'raises ArgumentError on invalid constructor types' do
      expect { described_class.new(raw_msg: 123) }.to raise_error(ArgumentError)
      expect { described_class.new(raw_msg: Wc3TestPackets.build_game_cancelled_packet, raw_sender_info: 'bad') }
        .to raise_error(ArgumentError)
    end

    it 'raises ParseError on truncated, mismatched packet_size, or malformed packets' do
      expect { described_class.new(raw_msg: "\xF7\x30".b) }.to raise_error(Wc3Protocol::ParseError)
      expect { described_class.new(raw_msg: [0xF7, 0x33, 8, 1].pack('CCS<C')) }.to raise_error(Wc3Protocol::ParseError)
      expect { described_class.new(raw_msg: [0xF7, 0x33, 0, 1].pack('CCS<L<')) }.to raise_error(Wc3Protocol::ParseError)
      expect { described_class.new(raw_msg: [0xF7, 0x33, 500, 1].pack('CCS<L<')) }.to raise_error(Wc3Protocol::ParseError)
      expect { described_class.new(raw_msg: [0xF7, 0x33, 10, 1, 0].pack('CCS<L<S<')) }.to raise_error(Wc3Protocol::ParseError)
      expect { described_class.new(raw_msg: [0xF7, 0x32, 16, 1, 2].pack('CCS<L<L<')) }.to raise_error(Wc3Protocol::ParseError)
      expect { described_class.new(raw_msg: [0xF7, 0x2F, 12, 0, 0].pack('CCS<L<L<')) }.to raise_error(Wc3Protocol::ParseError)
      expect { described_class.new(raw_msg: [0xF7, 0x30, 54].pack('CCS<') + ('A' * 50).b) }
        .to raise_error(Wc3Protocol::ParseError)

      # Missing NUL for encoded StatString
      no_stat_nul = [0xF7, 0x30, 0, 'P', 'X', '3', 'W', 27, 1, 0].pack('CCS<aaaaL<L<L<') + "name\x00pw\x00" + ('X' * 25).b
      no_stat_nul[2, 2] = [no_stat_nul.bytesize].pack('S<')
      expect { described_class.new(raw_msg: no_stat_nul) }.to raise_error(Wc3Protocol::ParseError)

      # Truncated decoded StatString (< 13 bytes)
      short_stat = Wc3TestPackets.build_game_info_packet(decoded_stat: "\x01\x02\x03".b)
      expect { described_class.new(raw_msg: short_stat) }.to raise_error(Wc3Protocol::ParseError)
    end
  end
end
