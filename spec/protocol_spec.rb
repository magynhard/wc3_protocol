# frozen_string_literal: true

require 'spec_helper'
require 'wc3_protocol/protocol'

RSpec.describe Wc3Protocol::Protocol do
  describe 'constants' do
    it 'freezes lookup tables and fixes WAR3 name' do
      expect(described_class::BYTE_MAGIC).to be_frozen
      expect(described_class::BYTE_OP_CODE).to be_frozen
      expect(described_class::BYTE_GAME_TYPE).to be_frozen
      expect(described_class::GAME_TYPES).to be_frozen
      expect(described_class::BYTE_GAME_TYPE['WAR3']).to eq('Reign of Chaos')
      expect(described_class::BYTE_GAME_TYPE['W3XP']).to eq('The Frozen Throne')
      expect(described_class::DEFAULT_VERSIONS).to be_frozen
      expect(described_class::DEFAULT_VERSIONS).to eq(%w[1.27 1.28 1.29 1.30 1.31 1.32 1.33 1.34 1.35 1.36])
      expect(described_class::DEFAULT_GAME_TYPES).to be_frozen
      expect(described_class::DEFAULT_GAME_TYPES).to eq(%w[TFT ROC])
    end

    it 'maps low and LAN opcodes with zero-padded hex keys' do
      expect(described_class::BYTE_OP_CODE['01']).to eq(:KEEP_ALIVE)
      expect(described_class::BYTE_OP_CODE['0a']).to eq(:HOST_STARTED_GAME)
      expect(described_class::BYTE_OP_CODE['0f']).to eq(:CHAT_RECEIVERS)
      expect(described_class::BYTE_OP_CODE['2f']).to eq(:LAN_GAME_QUERY)
      expect(described_class::BYTE_OP_CODE['30']).to eq(:GAME_INFORMATION)
      expect(described_class::BYTE_OP_CODE['31']).to eq(:GAME_CREATED)
      expect(described_class::BYTE_OP_CODE['32']).to eq(:PLAYERS_CHANGED)
      expect(described_class::BYTE_OP_CODE['33']).to eq(:GAME_CANCELLED)
      expect(described_class::BYTE_OP_CODE['48']).to eq(:GAMEPLAY_DATA_PART)
    end
  end

  describe '.normalize_game_type' do
    it 'normalizes TFT, ROC, W3XP, and WAR3 case-insensitively' do
      expect(described_class.normalize_game_type('TFT')).to eq('W3XP')
      expect(described_class.normalize_game_type(:tft)).to eq('W3XP')
      expect(described_class.normalize_game_type('w3xp')).to eq('W3XP')
      expect(described_class.normalize_game_type('ROC')).to eq('WAR3')
      expect(described_class.normalize_game_type(:roc)).to eq('WAR3')
      expect(described_class.normalize_game_type(' war3 ')).to eq('WAR3')
    end

    it 'raises ArgumentError for unsupported values' do
      [nil, '', 'WC4', 123, true, []].each do |invalid|
        expect { described_class.normalize_game_type(invalid) }.to raise_error(ArgumentError)
      end
    end
  end

  describe '.parse_version' do
    it 'extracts the minor integer for supported string and integer versions' do
      expect(described_class.parse_version('1.27')).to eq(27)
      expect(described_class.parse_version('1.27a')).to eq(27)
      expect(described_class.parse_version('1.27.1')).to eq(27)
      expect(described_class.parse_version('1.27.1a')).to eq(27)
      expect(described_class.parse_version('1.26.0.6401')).to eq(26)
      expect(described_class.parse_version(' 24 ')).to eq(24)
      expect(described_class.parse_version(27)).to eq(27)
      expect(described_class.parse_version(0)).to eq(0)
    end

    it 'raises ArgumentError for invalid versions' do
      [nil, '', 'invalid', '-1', -1, '2.0', '1.', 1.27, true, 0x1_0000_0000].each do |invalid|
        expect { described_class.parse_version(invalid) }.to raise_error(ArgumentError)
      end
    end
  end

  describe '.encode_stat_string and .decode_stat_string' do
    it 'round-trips all 256 byte values without emitting NUL bytes' do
      raw = (0..255).to_a.pack('C*')
      encoded = described_class.encode_stat_string(raw)

      expect(encoded.encoding).to eq(Encoding::ASCII_8BIT)
      expect(encoded).not_to include("\x00".b)
      expect(described_class.decode_stat_string(encoded)).to eq(raw)
    end

    it 'round-trips empty data and multi-block boundaries' do
      [0, 1, 6, 7, 8, 13, 14, 15, 29].each do |len|
        raw = Array.new(len) { |i| (i * 37) % 256 }.pack('C*')
        encoded = described_class.encode_stat_string(raw)
        expect(described_class.decode_stat_string(encoded)).to eq(raw)
      end
    end

    it 'accepts byte arrays and UTF-8 multi-byte strings, stops at NUL, and handles dangling control byte' do
      encoded = described_class.encode_stat_string([0, 1, 254, 255])
      with_trailing = encoded + "\x00\x01\x02\x03".b
      expect(described_class.decode_stat_string(with_trailing)).to eq([0, 1, 254, 255].pack('C*'))

      utf8 = 'Tänaris_Ö'
      expect(described_class.decode_stat_string(described_class.encode_stat_string(utf8)).force_encoding(Encoding::UTF_8))
        .to eq(utf8)
      expect(described_class.decode_stat_string("\x01".b)).to eq(''.b)
    end

    it 'raises ArgumentError on invalid input types or out-of-range byte arrays' do
      expect { described_class.encode_stat_string(123) }.to raise_error(ArgumentError)
      expect { described_class.encode_stat_string([256]) }.to raise_error(ArgumentError)
      expect { described_class.decode_stat_string(nil) }.to raise_error(ArgumentError)
      expect { described_class.decode_stat_string([-1]) }.to raise_error(ArgumentError)
    end
  end

  describe '.build_lan_game_query' do
    it 'builds an exact 16-byte 0x2F TFT query packet by default' do
      packet = described_class.build_lan_game_query
      expect(packet.encoding).to eq(Encoding::ASCII_8BIT)
      expect(packet.bytesize).to eq(16)
      expect(packet.bytes).to eq([
        0xF7, 0x2F, 0x10, 0x00,
        'P'.ord, 'X'.ord, '3'.ord, 'W'.ord,
        27, 0, 0, 0,
        0, 0, 0, 0
      ])
    end

    it 'supports ROC, patch strings, explicit game_id, and UINT32_MAX' do
      packet = described_class.build_lan_game_query(version: '1.26.0.6401', game_type: :roc, game_id: 42)
      expect(packet.bytes).to eq([
        0xF7, 0x2F, 0x10, 0x00,
        '3'.ord, 'R'.ord, 'A'.ord, 'W'.ord,
        26, 0, 0, 0,
        42, 0, 0, 0
      ])

      max_id_packet = described_class.build_lan_game_query(game_id: described_class::UINT32_MAX)
      expect(max_id_packet.byteslice(12, 4).unpack1('L<')).to eq(described_class::UINT32_MAX)
    end

    it 'raises ArgumentError on invalid game_id' do
      expect { described_class.build_lan_game_query(game_id: -1) }.to raise_error(ArgumentError)
      expect { described_class.build_lan_game_query(game_id: '1') }.to raise_error(ArgumentError)
      expect { described_class.build_lan_game_query(game_id: 0x1_0000_0000) }.to raise_error(ArgumentError)
    end
  end
end
