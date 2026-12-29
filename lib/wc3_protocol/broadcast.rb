# frozen_string_literal: true

require 'socket'
require_relative 'errors'
require_relative 'protocol'
require_relative 'message'
require_relative 'server_info'

module Wc3Protocol
  # Discovers open Warcraft III LAN games via UDP broadcast (or targeted unicast).
  class Broadcast
    # Backward-compatible mapping from shorthand game names to 4-byte product codes.
    GAME_TYPE = Protocol::GAME_TYPES

    RECV_BUFFER_SIZE = 4096

    class << self
      # Broadcasts (or unicasts) `0x2F` Warcraft III LAN game query packets for every
      # `(version, game_type)` combination on a single UDP socket and returns deduplicated
      # `ServerInfo` entries for all valid `0x30` responses received before `timeout`
      # seconds elapse.
      #
      # @param [Integer] port target UDP port (defaults to `6112`)
      # @param [String, Integer, Symbol, Array<String, Integer>, Range] version version(s) to query
      #   (defaults to `Protocol::DEFAULT_VERSIONS`: `'1.27'`..`'1.36'`; also accepts `:all`)
      # @param [String, Symbol, Array<String, Symbol>] game_type game type(s) to query
      #   (defaults to `Protocol::DEFAULT_GAME_TYPES`: `['TFT', 'ROC']`; also accepts `:all`)
      # @param [Numeric] timeout listen window in seconds (must be finite and `> 0`)
      # @param [String] broadcast_address destination IPv4 broadcast or unicast host
      # @param [String] bind_address local IPv4 interface address to bind
      # @param [Integer] bind_port local UDP port (`0` lets the OS pick an ephemeral port)
      # @return [Array<Wc3Protocol::ServerInfo>] discovered games
      # @raise [ArgumentError] if any argument is invalid
      def find_games(
        port: Protocol::DEFAULT_PORT,
        version: Protocol::DEFAULT_VERSIONS,
        game_type: Protocol::DEFAULT_GAME_TYPES,
        timeout: Protocol::DEFAULT_TIMEOUT,
        broadcast_address: Protocol::DEFAULT_BROADCAST_ADDRESS,
        bind_address: '0.0.0.0',
        bind_port: 0
      )
        validate_port!(port, name: 'port', min: 1)
        validate_port!(bind_port, name: 'bind_port', min: 0)
        timeout_seconds = validate_timeout!(timeout)
        validate_address!(broadcast_address, name: 'broadcast_address')
        validate_address!(bind_address, name: 'bind_address')

        versions = normalize_versions(version)
        game_types = normalize_game_types(game_type)
        payloads = versions.flat_map do |ver|
          game_types.map { |gt| Protocol.build_lan_game_query(version: ver, game_type: gt) }
        end

        udp_socket = UDPSocket.new(Socket::AF_INET)
        begin
          send_broadcast_requests(
            udp_socket,
            payloads: payloads,
            port: port,
            broadcast_address: broadcast_address,
            bind_address: bind_address,
            bind_port: bind_port
          )
          servers = receive_broadcast_responses(udp_socket, timeout: timeout_seconds)
        ensure
          udp_socket.close unless udp_socket.closed?
        end

        servers
      end

      private

      def send_broadcast_requests(udp_socket, payloads:, port:, broadcast_address:, bind_address:, bind_port:)
        udp_socket.setsockopt(Socket::SOL_SOCKET, Socket::SO_REUSEADDR, true) if bind_port.positive?
        udp_socket.setsockopt(Socket::SOL_SOCKET, Socket::SO_BROADCAST, true)
        udp_socket.bind(bind_address, bind_port)
        payloads.each do |payload|
          udp_socket.send(payload, 0, broadcast_address, port)
        end
      end

      def receive_broadcast_responses(udp_socket, timeout:)
        servers = {}
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout

        loop do
          remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
          break if remaining <= 0

          ready = IO.select([udp_socket], nil, nil, remaining)
          break unless ready

          consecutive_errors = 0
          loop do
            break if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

            result = recv_packet_nonblock(udp_socket)
            break if result == :wait_readable

            if result == :error
              consecutive_errors += 1
              break if consecutive_errors >= 16

              next
            end

            consecutive_errors = 0
            raw_msg, sender_info = result
            record_game_info(servers, raw_msg, sender_info)
          end
        end

        servers.values
      end

      def recv_packet_nonblock(udp_socket)
        udp_socket.recvfrom_nonblock(RECV_BUFFER_SIZE, exception: false)
      rescue Errno::ECONNRESET, Errno::EHOSTUNREACH, Errno::ENETUNREACH, Errno::EMSGSIZE, Errno::ECONNREFUSED
        :error
      end

      def record_game_info(servers, raw_msg, sender_info)
        message = Message.new(raw_msg: raw_msg, raw_sender_info: sender_info)
        return unless message.lan? && message.op_code_name == :GAME_INFORMATION

        info = ServerInfo.new(message)
        key = [info.remote_address, info.game_port, info.game_id, message.game_type_code, info.game_version]
        servers[key] = info
      rescue ParseError
        # Ignore malformed or unrelated UDP packets received on the socket.
      end

      def normalize_versions(value)
        raw_values =
          if value == :all || (value.is_a?(String) && value.strip.casecmp('all').zero?)
            Protocol::DEFAULT_VERSIONS
          elsif value.is_a?(Range)
            if value.begin.nil? || value.end.nil?
              raise ArgumentError, "Invalid version range: #{value.inspect} (expected bounded Integer or String range)"
            end

            unless (value.begin.is_a?(Integer) || value.begin.is_a?(String)) &&
                   (value.end.is_a?(Integer) || value.end.is_a?(String))
              raise ArgumentError, "Invalid version range: #{value.inspect} (expected Integer or String endpoints)"
            end

            items = value.to_a
            raise ArgumentError, "Invalid version range: #{value.inspect} (range is empty)" if items.empty?

            items
          elsif value.is_a?(Array)
            raise ArgumentError, 'Invalid version: [] (expected at least one version)' if value.empty?

            value
          else
            [value]
          end

        raw_values.map { |entry| Protocol.parse_version(entry) }.uniq
      end

      def normalize_game_types(value)
        raw_values =
          if value == :all || (value.is_a?(String) && value.strip.casecmp('all').zero?)
            Protocol::DEFAULT_GAME_TYPES
          elsif value.is_a?(Array)
            raise ArgumentError, 'Invalid game_type: [] (expected at least one game_type)' if value.empty?

            value
          else
            [value]
          end

        raw_values.map { |entry| Protocol.normalize_game_type(entry) }.uniq
      end

      def validate_port!(value, name:, min:)
        unless value.is_a?(Integer) && value.between?(min, 65_535)
          raise ArgumentError, "Invalid #{name}: #{value.inspect} (expected Integer in #{min}..65535)"
        end
      end

      def validate_timeout!(value)
        unless value.is_a?(Numeric) && !value.is_a?(Complex)
          raise ArgumentError, "Invalid timeout: #{value.inspect} (expected positive finite Numeric)"
        end

        seconds = value.to_f
        unless seconds.finite? && seconds.positive?
          raise ArgumentError, "Invalid timeout: #{value.inspect} (expected positive finite Numeric)"
        end

        seconds
      end

      def validate_address!(value, name:)
        unless value.is_a?(String) && !value.strip.empty? && !value.match?(/[[:cntrl:]]/)
          raise ArgumentError, "Invalid #{name}: #{value.inspect} (expected non-empty IPv4 String without control characters)"
        end
      end
    end
  end
end
