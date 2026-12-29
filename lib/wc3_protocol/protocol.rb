# frozen_string_literal: true

module Wc3Protocol
  # Warcraft III LAN/Battle.net packet constants and low-level encoding helpers.
  module Protocol
    MAGIC_LAN = 0xF7
    MAGIC_BATTLE_NET = 0xFF
    DEFAULT_PORT = 6112
    DEFAULT_BROADCAST_ADDRESS = '255.255.255.255'
    DEFAULT_VERSION = '1.27'
    DEFAULT_VERSIONS = %w[1.27 1.28 1.29 1.30 1.31 1.32 1.33 1.34 1.35 1.36].freeze
    DEFAULT_GAME_TYPE = 'TFT'
    DEFAULT_GAME_TYPES = %w[TFT ROC].freeze
    DEFAULT_TIMEOUT = 1.0
    UINT32_MAX = 0xFFFF_FFFF

    BYTE_MAGIC = {
      'f7' => 'LAN',
      'ff' => 'BATTLE_NET'
    }.freeze

    BYTE_OP_CODE = {
      '01' => :KEEP_ALIVE,
      '04' => :JOINED_PLAYER_INFORMATION,
      '06' => :PLAYER_INFO,
      '07' => :PLAYER_LEFT_GAME,
      '08' => :PLAYER_LOADED_GAME,
      '09' => :SLOTS_CHANGED,
      '0a' => :HOST_STARTED_GAME,
      '0b' => :START_LOADING_INFO,
      '0c' => :GAMEPLAY_DATA,
      '0e' => :GAMEPLAY_DESYNC,
      '0f' => :CHAT_RECEIVERS,
      '14' => :PLAYER_KICKED,
      '1b' => :PLAYER_DISCONNECTED,
      '1e' => :PLAYER_JOIN_REQUEST,
      '21' => :PLAYER_LEAVE_REQUEST,
      '23' => :PLAYER_FINISHED_LOADING,
      '26' => :PLAYER_ACTION,
      '27' => :SYNC_HASH,
      '28' => :CHAT_OR_SLOT_ACTION,
      '2f' => :LAN_GAME_QUERY,
      '30' => :GAME_INFORMATION,
      '31' => :GAME_CREATED,
      '32' => :PLAYERS_CHANGED,
      '33' => :GAME_CANCELLED,
      '3d' => :MAP_CHECK,
      '3f' => :MAP_DOWNLOAD_REQUEST,
      '42' => :MAP_SIZE,
      '43' => :MAP_DATA,
      '44' => :MAP_DATA_ACK,
      '45' => :MAP_DOWNLOAD_REFUSED,
      '46' => :KEEP_ALIVE_RESPONSE,
      '48' => :GAMEPLAY_DATA_PART
    }.freeze

    BYTE_GAME_TYPE = {
      'W3XP' => 'The Frozen Throne',
      'WAR3' => 'Reign of Chaos'
    }.freeze

    GAME_TYPES = {
      'TFT' => 'W3XP',
      'ROC' => 'WAR3'
    }.freeze

    class << self
      # Normalizes a game type identifier (`TFT`, `ROC`, `W3XP`, or `WAR3`)
      # to its 4-byte Warcraft III product code (`'W3XP'` or `'WAR3'`).
      #
      # @param [String, Symbol] game_type
      # @return [String] `'W3XP'` or `'WAR3'`
      # @raise [ArgumentError] if the game type is not supported
      def normalize_game_type(game_type)
        unless game_type.is_a?(String) || game_type.is_a?(Symbol)
          raise ArgumentError, "Unsupported game_type: #{game_type.inspect} (expected TFT, ROC, W3XP, or WAR3)"
        end

        normalized = game_type.to_s.strip.upcase
        return normalized if BYTE_GAME_TYPE.key?(normalized)
        return GAME_TYPES[normalized] if GAME_TYPES.key?(normalized)

        raise ArgumentError, "Unsupported game_type: #{game_type.inspect} (expected TFT, ROC, W3XP, or WAR3)"
      end

      # Parses a Warcraft III patch version into the minor uint32 integer used
      # on the wire (e.g. `'1.27'`, `'1.27a'`, `'1.27.1'`, `'1.26.0.6401'`, or `27`).
      #
      # @param [String, Integer] version
      # @return [Integer] uint32 minor version number
      # @raise [ArgumentError] if the version format or range is invalid
      def parse_version(version)
        minor =
          if version.is_a?(Integer)
            version
          elsif version.is_a?(String)
            stripped = version.strip
            if (match = /\A1\.(\d+)(?:(?:\.\d+)*[a-z]?)\z/i.match(stripped))
              match[1].to_i
            elsif (match = /\A(\d+)\z/.match(stripped))
              match[1].to_i
            else
              raise ArgumentError, "Invalid version: #{version.inspect}"
            end
          else
            raise ArgumentError, "Invalid version: #{version.inspect}"
          end

        unless minor.between?(0, UINT32_MAX)
          raise ArgumentError, "Version out of uint32 range: #{version.inspect}"
        end

        minor
      end

      # Encodes raw bytes using Warcraft III's StatString scheme (7-byte blocks
      # prefixed by a control byte so no zero bytes appear in the encoded payload).
      # Does not append the terminating NUL byte.
      #
      # @param [String, Array<Integer>] data
      # @return [String] binary (`ASCII-8BIT`) encoded string without trailing NUL
      # @raise [ArgumentError] if `data` is not a String or Array of bytes
      def encode_stat_string(data)
        bytes = extract_byte_array(data)
        output = []

        bytes.each_slice(7) do |chunk|
          mask = 1
          encoded_chunk = []

          chunk.each_with_index do |byte, idx|
            if byte.even?
              encoded_chunk << (byte + 1)
            else
              mask |= (1 << (idx + 1))
              encoded_chunk << byte
            end
          end

          output << mask
          output.concat(encoded_chunk)
        end

        output.pack('C*')
      end

      # Decodes a Warcraft III StatString up to (and excluding) the first NUL byte.
      #
      # @param [String, Array<Integer>] data
      # @return [String] binary (`ASCII-8BIT`) decoded bytes
      # @raise [ArgumentError] if `data` is not a String or Array of bytes
      def decode_stat_string(data)
        bytes = extract_byte_array(data)
        output = []
        mask = 0

        bytes.each_with_index do |byte, idx|
          break if byte.zero?

          mod = idx % 8
          if mod.zero?
            mask = byte
          else
            decoded = (mask & (1 << mod)).zero? ? byte - 1 : byte
            output << (decoded & 0xFF)
          end
        end

        output.pack('C*')
      end

      # Builds a 16-byte `0x2F` LAN game query UDP packet.
      #
      # @param [String, Integer] version Warcraft III version (e.g. `'1.27'` or `27`)
      # @param [String, Symbol] game_type `'TFT'`, `'ROC'`, `'W3XP'`, or `'WAR3'`
      # @param [Integer] game_id game ID (0 for broadcast discovery)
      # @return [String] 16-byte binary (`ASCII-8BIT`) packet
      # @raise [ArgumentError] if any parameter is invalid
      def build_lan_game_query(version: DEFAULT_VERSION, game_type: DEFAULT_GAME_TYPE, game_id: 0)
        version_int = parse_version(version)
        product_code = normalize_game_type(game_type)

        unless game_id.is_a?(Integer) && game_id.between?(0, UINT32_MAX)
          raise ArgumentError, "Invalid game_id: #{game_id.inspect} (expected Integer in 0..#{UINT32_MAX})"
        end

        [MAGIC_LAN, 0x2F, 16, product_code.reverse, version_int, game_id].pack('CCS<a4L<L<')
      end

      private

      def extract_byte_array(data)
        return data.b.bytes if data.is_a?(String)

        if data.is_a?(Array)
          data.each do |byte|
            unless byte.is_a?(Integer) && byte.between?(0, 0xFF)
              raise ArgumentError, "Invalid byte value: #{byte.inspect} (expected Integer in 0..255)"
            end
          end
          return data
        end

        raise ArgumentError, "Expected String or Array<Integer>, got #{data.class}"
      end
    end
  end
end
