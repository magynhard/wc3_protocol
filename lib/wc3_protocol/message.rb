# frozen_string_literal: true

require_relative 'errors'
require_relative 'protocol'

module Wc3Protocol
  # Parses raw Warcraft III UDP/TCP packets into structured attributes.
  # Currently decodes all LAN UDP packet bodies (`0x2F`, `0x30`, `0x31`, `0x32`, `0x33`)
  # and safely extracts header fields for all other packets.
  class Message
    HEADER_SIZE = 4
    MIN_GAME_QUERY_SIZE = 16
    MIN_GAME_INFO_SIZE = 45
    GAME_INFO_TRAILER_SIZE = 22
    MIN_PLAYERS_CHANGED_SIZE = 16
    MIN_GAME_CANCELLED_SIZE = 8
    MIN_DECODED_STAT_SIZE = 13
    SHA1_BYTE_SIZE = 20

    attr_reader :sender_address_family,
                :sender_port,
                :sender_hostname,
                :sender_ip_address,
                :raw_bytes,
                :raw_bytes_hex,
                :magic_byte,
                :raw_magic_byte,
                :op_code,
                :op_code_name,
                :packet_size,
                :game_type,
                :game_type_code,
                :game_version,
                :game_id,
                :tick_counts_ms,
                :game_settings,
                :game_name,
                :game_password,
                :game_map_path,
                :game_map_name,
                :game_host_name,
                :game_map_width,
                :game_map_height,
                :game_map_checksum,
                :game_map_sha1,
                :game_number_of_slots,
                :game_flags,
                :game_player_slots,
                :game_non_computer_slots,
                :game_computer_or_closed_slots,
                :game_remaining_slots,
                :game_filled_slots,
                :game_uptime_seconds,
                :game_port

    # @note For `0x30` packets, this follows the real Warcraft III `W3GS_GAMEINFO` wire
    #   layout (`game_version`, `game_name`, NUL-terminated `game_password`, `entryKey`
    #   mapped to `tick_counts_ms`, and trailer `game_uptime_seconds`), which refines the
    #   incomplete packet table in `doc/Warcraft III Game Packet Specs.pdf`. Slot counts
    #   reflect raw wire arithmetic without clamping.
    # @param [String] raw_msg raw packet bytes
    # @param [Array, nil] raw_sender_info socket sender array `[family, port, hostname, ip]`
    # @raise [ArgumentError] if `raw_msg` is not a String or `raw_sender_info` is neither Array nor nil
    # @raise [Wc3Protocol::ParseError] if the packet is truncated or malformed
    def initialize(raw_msg:, raw_sender_info: nil)
      raise ArgumentError, "Expected String for raw_msg, got #{raw_msg.class}" unless raw_msg.is_a?(String)

      unless raw_sender_info.nil? || raw_sender_info.is_a?(Array)
        raise ArgumentError, "Expected Array or nil for raw_sender_info, got #{raw_sender_info.class}"
      end

      parse_message(raw_msg.b, raw_sender_info)
    end

    # @return [Boolean] `true` if the packet uses the LAN magic byte (`0xF7`)
    def lan?
      @magic_byte == 'LAN'
    end

    # @return [Boolean] `true` if the packet uses the Battle.net magic byte (`0xFF`)
    def battle_net?
      @magic_byte == 'BATTLE_NET'
    end

    private

    def parse_message(binary, sender_info)
      if binary.bytesize < HEADER_SIZE
        raise ParseError, "Packet too short: expected at least #{HEADER_SIZE} bytes, got #{binary.bytesize}"
      end

      @raw_bytes = binary.bytes
      @raw_bytes_hex = @raw_bytes.map { |byte| format('%02x', byte) }

      @raw_magic_byte = format('%02x', binary.getbyte(0))
      @magic_byte = Protocol::BYTE_MAGIC[@raw_magic_byte]
      @op_code = format('%02x', binary.getbyte(1))
      @op_code_name = Protocol::BYTE_OP_CODE[@op_code]
      @packet_size = binary.byteslice(2, 2).unpack1('S<')
      if @packet_size < HEADER_SIZE || @packet_size != binary.bytesize
        raise ParseError, "Invalid packet_size: header declares #{@packet_size} bytes, got #{binary.bytesize}"
      end

      if sender_info
        @sender_address_family = sender_info[0]
        @sender_port = sender_info[1]
        @sender_hostname = sender_info[2]
        @sender_ip_address = sender_info[3]
      end

      return unless lan?

      case @op_code
      when '2f', '31'
        ensure_exact_bytes!(binary, MIN_GAME_QUERY_SIZE, "LAN opcode 0x#{@op_code}")
        parse_game_header(binary)
      when '30'
        parse_game_information(binary)
      when '32'
        parse_players_changed(binary)
      when '33'
        parse_game_cancelled(binary)
      end
    end

    def parse_game_header(binary)
      ensure_min_bytes!(binary, MIN_GAME_QUERY_SIZE, "LAN opcode 0x#{@op_code}")

      @game_type_code = binary.byteslice(4, 4).reverse
      @game_type = Protocol::BYTE_GAME_TYPE[@game_type_code]
      @game_version = "1.#{binary.byteslice(8, 4).unpack1('L<')}"
      @game_id = binary.byteslice(12, 4).unpack1('L<')
    end

    def parse_game_information(binary)
      ensure_min_bytes!(binary, MIN_GAME_INFO_SIZE, 'LAN opcode 0x30')

      parse_game_header(binary)
      @tick_counts_ms = binary.byteslice(16, 4).unpack1('L<')

      name_null = binary.index("\x00".b, 20)
      raise ParseError, 'Missing NUL terminator for game_name in 0x30 packet' unless name_null

      @game_name = decode_utf8(binary.byteslice(20, name_null - 20))

      password_start = name_null + 1
      password_null = binary.index("\x00".b, password_start)
      raise ParseError, 'Missing NUL terminator for game_password in 0x30 packet' unless password_null

      @game_password = decode_utf8(binary.byteslice(password_start, password_null - password_start))

      stat_start = password_null + 1
      stat_null = binary.index("\x00".b, stat_start)
      raise ParseError, 'Missing NUL terminator for encoded StatString in 0x30 packet' unless stat_null

      trailer_start = stat_null + 1
      ensure_min_bytes!(binary, trailer_start + GAME_INFO_TRAILER_SIZE, 'LAN opcode 0x30 trailer')

      encoded_stat = binary.byteslice(stat_start, stat_null - stat_start)
      parse_stat_string(Protocol.decode_stat_string(encoded_stat))

      @game_number_of_slots,
        @game_flags,
        @game_player_slots,
        @game_non_computer_slots,
        @game_uptime_seconds,
        @game_port = binary.byteslice(trailer_start, GAME_INFO_TRAILER_SIZE).unpack('L<L<L<L<L<S<')

      @game_computer_or_closed_slots = @game_number_of_slots - @game_non_computer_slots
      @game_filled_slots = @game_computer_or_closed_slots + @game_player_slots
      @game_remaining_slots = @game_number_of_slots - @game_filled_slots
    end

    def parse_stat_string(decoded)
      ensure_min_bytes!(decoded, MIN_DECODED_STAT_SIZE, 'decoded 0x30 StatString')

      @game_settings,
        _zero_byte,
        @game_map_width,
        @game_map_height,
        @game_map_checksum = decoded.byteslice(0, MIN_DECODED_STAT_SIZE).unpack('L<CS<S<L<')

      map_start = MIN_DECODED_STAT_SIZE
      map_null = decoded.index("\x00".b, map_start)
      map_length = map_null ? (map_null - map_start) : (decoded.bytesize - map_start)

      @game_map_path = decode_utf8(decoded.byteslice(map_start, map_length))
      @game_map_name = @game_map_path.split(%r{[\\/]}).reject(&:empty?).last || ''

      return unless map_null && (map_null + 1) < decoded.bytesize

      host_start = map_null + 1
      host_null = decoded.index("\x00".b, host_start)
      host_length = host_null ? (host_null - host_start) : (decoded.bytesize - host_start)
      @game_host_name = decode_utf8(decoded.byteslice(host_start, host_length))

      return unless host_null && decoded.getbyte(host_null + 1)&.zero?
      return unless decoded.bytesize >= host_null + 2 + SHA1_BYTE_SIZE

      @game_map_sha1 = decoded.byteslice(host_null + 2, SHA1_BYTE_SIZE).unpack1('H*')
    end

    def parse_players_changed(binary)
      ensure_exact_bytes!(binary, MIN_PLAYERS_CHANGED_SIZE, 'LAN opcode 0x32')

      @game_id, @game_filled_slots, @game_number_of_slots = binary.byteslice(4, 12).unpack('L<L<L<')
      @game_remaining_slots = @game_number_of_slots - @game_filled_slots
    end

    def parse_game_cancelled(binary)
      ensure_exact_bytes!(binary, MIN_GAME_CANCELLED_SIZE, 'LAN opcode 0x33')

      @game_id = binary.byteslice(4, 4).unpack1('L<')
    end

    def ensure_min_bytes!(binary, required, label)
      return if binary.bytesize >= required

      raise ParseError, "#{label} too short: expected at least #{required} bytes, got #{binary.bytesize}"
    end

    def ensure_exact_bytes!(binary, required, label)
      return if binary.bytesize == required

      raise ParseError, "#{label} invalid length: expected #{required} bytes, got #{binary.bytesize}"
    end

    def decode_utf8(bytes)
      str = bytes.force_encoding(Encoding::UTF_8)
      str.valid_encoding? ? str : str.scrub
    end
  end
end
