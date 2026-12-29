# frozen_string_literal: true

require_relative 'wc3_protocol/errors'
require_relative 'wc3_protocol/version'
require_relative 'wc3_protocol/protocol'
require_relative 'wc3_protocol/message'
require_relative 'wc3_protocol/server_info'
require_relative 'wc3_protocol/broadcast'

# Find and retrieve information about Warcraft III games on LAN.
module Wc3Protocol
  # Convenience wrapper delegating to {Wc3Protocol::Broadcast.find_games}.
  #
  # @return [Array<Wc3Protocol::ServerInfo>] discovered games
  def self.find_games(**kwargs)
    Broadcast.find_games(**kwargs)
  end
end
