# frozen_string_literal: true

require 'spec_helper'
require 'wc3_protocol'
require_relative 'support/mock_wc3_server'

RSpec.describe Wc3Protocol do
  it 'has a valid version number' do
    expect(Wc3Protocol::VERSION).to eq('0.1.0')
  end

  it 'defines ParseError under Error' do
    expect(Wc3Protocol::ParseError).to be < Wc3Protocol::Error
    expect(Wc3Protocol::Error).to be < StandardError
  end

  it 'exposes Wc3Protocol.find_games delegating all kwargs to Broadcast.find_games' do
    server = MockWc3Server.new(responses: [Wc3TestPackets.build_game_info_packet(game_name: 'Wrapper Game', game_type_code: 'WAR3')])

    games = described_class.find_games(
      port: server.port,
      version: '1.27.1a',
      game_type: :roc,
      broadcast_address: '127.0.0.1',
      bind_address: '127.0.0.1',
      timeout: 0.15
    )

    expect(games.map(&:name)).to eq(['Wrapper Game'])
    expect(server.received_packets.first[:data]).to eq(
      Wc3Protocol::Protocol.build_lan_game_query(version: '1.27.1a', game_type: :roc)
    )
  ensure
    server&.stop
  end
end
