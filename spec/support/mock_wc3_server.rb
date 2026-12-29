# frozen_string_literal: true

require 'socket'
require 'wc3_protocol/protocol'

module Wc3TestPackets
  module_function

  def build_stat_string(
    game_settings: 0x0000_0001,
    zero_byte: 0,
    map_width: 128,
    map_height: 128,
    map_checksum: 0xDEAD_BEEF,
    map_path: 'Maps\\Download\\(4)Tanaris.w3x',
    host_name: 'Thrall',
    include_host: true,
    include_sha1: true,
    map_sha1_hex: '0123456789abcdef0123456789abcdef01234567'
  )
    decoded = [game_settings, zero_byte, map_width, map_height, map_checksum].pack('L<CS<S<L<')
    decoded << map_path.b

    if include_host
      decoded << "\x00".b
      decoded << host_name.b
      if include_sha1
        decoded << "\x00\x00".b
        decoded << [map_sha1_hex].pack('H*')
      else
        decoded << "\x00".b
      end
    end

    decoded
  end

  def build_game_info_packet(
    game_type_code: 'W3XP',
    version: 27,
    game_id: 1,
    tick_counts_ms: 12_345,
    game_name: 'Local game (Thrall)',
    game_password: '',
    decoded_stat: build_stat_string,
    number_of_slots: 4,
    game_flags: 0x09,
    player_slots: 2,
    non_computer_slots: 3,
    uptime_seconds: 42,
    game_port: 6112
  )
    encoded_stat = Wc3Protocol::Protocol.encode_stat_string(decoded_stat)
    body = [game_type_code.reverse, version, game_id, tick_counts_ms].pack('a4L<L<L<')
    body << game_name.b << "\x00".b
    body << game_password.b << "\x00".b
    body << encoded_stat << "\x00".b
    body << [number_of_slots, game_flags, player_slots, non_computer_slots, uptime_seconds, game_port].pack('L<L<L<L<L<S<')

    total_length = 4 + body.bytesize
    [0xF7, 0x30, total_length].pack('CCS<') + body
  end

  def build_game_created_packet(game_type_code: 'W3XP', version: 27, game_id: 7)
    [0xF7, 0x31, 16, game_type_code.reverse, version, game_id].pack('CCS<a4L<L<')
  end

  def build_players_changed_packet(game_id: 7, filled_slots: 3, total_slots: 8)
    [0xF7, 0x32, 16, game_id, filled_slots, total_slots].pack('CCS<L<L<L<')
  end

  def build_game_cancelled_packet(game_id: 7)
    [0xF7, 0x33, 8, game_id].pack('CCS<L<')
  end
end

class MockWc3Server
  attr_reader :port

  def initialize(responses: [], respond: nil)
    @responses = responses
    @respond = respond
    @mutex = Mutex.new
    @received = []
    @socket = UDPSocket.new(Socket::AF_INET)
    @socket.bind('127.0.0.1', 0)
    @port = @socket.addr[1]
    @running = true
    @thread = Thread.new { serve_loop }
  end

  def received_packets
    @mutex.synchronize { @received.dup }
  end

  def stop
    @running = false
    @thread&.join(2)
    @socket.close unless @socket.closed?
  end

  private

  def serve_loop
    while @running
      ready = IO.select([@socket], nil, nil, 0.05)
      next unless ready

      begin
        data, sender = @socket.recvfrom_nonblock(4096)
      rescue IO::WaitReadable, IOError, Errno::EBADF
        next
      end

      @mutex.synchronize { @received << { data: data, sender: sender } }

      payloads = @respond ? Array(@respond.call(data, sender)) : @responses
      payloads.each do |payload|
        @socket.send(payload, 0, sender[3], sender[1])
      end
    end
  rescue IOError, Errno::EBADF
    # Socket closed during shutdown.
  end
end
