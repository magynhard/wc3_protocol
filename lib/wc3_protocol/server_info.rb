# frozen_string_literal: true

require 'json'
require_relative 'message'

module Wc3Protocol
  # Value object representing a discovered Warcraft III LAN game (`0x30` response).
  class ServerInfo
    attr_reader :name,
                :taken_slots,
                :max_slots,
                :remaining_slots,
                :player_slots,
                :computer_or_closed_slots,
                :map_name,
                :map_path,
                :map_width,
                :map_height,
                :map_checksum,
                :map_sha1,
                :host_name,
                :game_id,
                :game_type,
                :game_version,
                :game_flags,
                :game_settings,
                :uptime_seconds,
                :game_port,
                :remote_address,
                :remote_port

    # @param [Wc3Protocol::Message] message parsed LAN `0x30` (`:GAME_INFORMATION`) message
    # @raise [ArgumentError] if `message` is not a LAN `GAME_INFORMATION` `Wc3Protocol::Message`
    def initialize(message)
      unless message.is_a?(Message) && message.lan? && message.op_code_name == :GAME_INFORMATION
        raise ArgumentError, 'Expected a LAN :GAME_INFORMATION Wc3Protocol::Message'
      end

      @name = message.game_name
      @taken_slots = message.game_filled_slots
      @max_slots = message.game_number_of_slots
      @remaining_slots = message.game_remaining_slots
      @player_slots = message.game_player_slots
      @computer_or_closed_slots = message.game_computer_or_closed_slots
      @map_name = message.game_map_name
      @map_path = message.game_map_path
      @map_width = message.game_map_width
      @map_height = message.game_map_height
      @map_checksum = message.game_map_checksum
      @map_sha1 = message.game_map_sha1
      @host_name = message.game_host_name
      @game_id = message.game_id
      @game_type = message.game_type
      @game_version = message.game_version
      @game_flags = message.game_flags
      @game_settings = message.game_settings
      @uptime_seconds = message.game_uptime_seconds
      @game_port = message.game_port
      @remote_address = message.sender_ip_address
      @remote_port = message.sender_port
    end

    # Returns all server attributes as a Hash with string keys.
    #
    # @return [Hash<String, Object>]
    def to_h
      {
        'name' => @name,
        'taken_slots' => @taken_slots,
        'max_slots' => @max_slots,
        'remaining_slots' => @remaining_slots,
        'player_slots' => @player_slots,
        'computer_or_closed_slots' => @computer_or_closed_slots,
        'map_name' => @map_name,
        'map_path' => @map_path,
        'map_width' => @map_width,
        'map_height' => @map_height,
        'map_checksum' => @map_checksum,
        'map_sha1' => @map_sha1,
        'host_name' => @host_name,
        'game_id' => @game_id,
        'game_type' => @game_type,
        'game_version' => @game_version,
        'game_flags' => @game_flags,
        'game_settings' => @game_settings,
        'uptime_seconds' => @uptime_seconds,
        'game_port' => @game_port,
        'remote_address' => @remote_address,
        'remote_port' => @remote_port
      }
    end

    # Serializes the server info to JSON, forwarding optional generator arguments.
    #
    # @param [Array] args optional arguments forwarded to `Hash#to_json`
    # @return [String]
    def to_json(*args)
      to_h.to_json(*args)
    end

    # @param [Object] other
    # @return [Boolean]
    def ==(other)
      other.instance_of?(self.class) && to_h == other.to_h
    end

    # @param [Object] other
    # @return [Boolean]
    def eql?(other)
      other.instance_of?(self.class) && to_h.eql?(other.to_h)
    end

    # @return [Integer]
    def hash
      [self.class, to_h].hash
    end

    # @return [String]
    def to_s
      display_port = @game_port || @remote_port
      display_host = @remote_address || 'unknown'
      display_name = @name.to_s.empty? ? 'Unnamed game' : @name
      "#{display_name} (#{display_host}:#{display_port}) [#{@taken_slots}/#{@max_slots}]"
    end
  end
end
