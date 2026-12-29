# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.2.0] - 2026-12-29

### Added

- `Wc3Protocol::Protocol::DEFAULT_VERSIONS` (`1.27`..`1.36`) and `DEFAULT_GAME_TYPES` (`%w[TFT ROC]`) frozen constants.
- Multi-version and multi-game-type support in `find_games`: `version:` accepts a single value, `Array`, bounded `Range` (`Integer` or `String`), or `:all` / `'all'`; `game_type:` accepts a single value, `Array`, or `:all` / `'all'`.

### Changed

- `Wc3Protocol.find_games` and `Wc3Protocol::Broadcast.find_games` now default to querying all `DEFAULT_GAME_TYPES` across `DEFAULT_VERSIONS` over a single UDP socket within one `timeout` window.
- Response deduplication key now includes `game_version` (`[remote_address, game_port, game_id, game_type_code, game_version]`).

## [0.1.0] - 2026-12-29

### Added

- `Wc3Protocol.find_games` convenience wrapper delegating to `Wc3Protocol::Broadcast.find_games`.
- `Wc3Protocol::Error` and `Wc3Protocol::ParseError` error hierarchy in `lib/wc3_protocol/errors.rb`.
- `Wc3Protocol::Protocol` helpers: `normalize_game_type`, `parse_version`, `encode_stat_string`, `decode_stat_string`, and `build_lan_game_query`, plus full opcode mapping from the Warcraft III packet specs.
- `Wc3Protocol::Message` support for LAN UDP opcodes `0x2F`, `0x30`, `0x31`, `0x32`, and `0x33`, exposing `raw_magic_byte`, `op_code_name`, `game_type_code`, `game_password`, `game_map_path`, `game_host_name`, `game_map_checksum`, `game_map_sha1`, and `game_uptime_seconds`.
- `Wc3Protocol::ServerInfo` attributes (`game_port`, `game_id`, `host_name`, `map_path`, `map_width`, `map_height`, `map_checksum`, `map_sha1`, `game_flags`, `game_settings`, `player_slots`, `computer_or_closed_slots`, `remaining_slots`, `uptime_seconds`) plus `#to_h`, `#to_json(*args)`, `#==`, `#eql?`, `#hash`, and `#to_s`.
- Configurable `timeout:`, `broadcast_address:`, `bind_address:`, and `bind_port: 0` (ephemeral local port) on `Broadcast.find_games` with response deduplication.
- Optional RBS type signatures in `sig/wc3_protocol.rbs` validated via `bundle exec rake rbs`.
- Comprehensive RSpec suite covering `Protocol`, `Message`, `ServerInfo`, and loopback UDP `Broadcast.find_games`.
- `AGENTS.md` repository instructions and this `CHANGELOG.md`.
- Project logo (`doc/_assets/logo.svg` and `doc/_assets/logo.png`) embedded in `README.md`.

### Changed

- `Broadcast.find_games` now sends to `port:` (default `6112`) and binds locally to `bind_port: 0` by default to avoid `Errno::EADDRINUSE` when Warcraft III runs locally.
- Replaced `Timeout.timeout` and class-level `@udp_socket` with a thread-safe local `UDPSocket`, `IO.select`, `recvfrom_nonblock`, and a monotonic deadline.
- Removed `ostruct`, `timeout`, and `stringio` stdlib `require`s.
- Froze all `Protocol` lookup hashes and corrected `BYTE_GAME_TYPE['WAR3']` from `'Realms of Chaos'` to `'Reign of Chaos'`.
- Removed unused global `CustomError` (`lib/custom_errors/custom_error.rb`) and `Rakefile` `:playground` task.
- Updated `wc3_protocol.gemspec` (`required_ruby_version >= 3.0.0`, clean metadata URIs, excluded dev/test/PDF files from gem), made `bin/console` executable and fixed its `require`, and updated `README.md`.

### Fixed

- Fixed `Message#battle_net?` and `Message#lan?` always returning `false`/`true` because `@magic_byte` stores `'LAN'`/`'BATTLE_NET'` rather than `'ff'`.
- Fixed `Message#raw_bytes_hex` and `Message#tick_counts_ms` always returning `nil` due to instance-variable typos.
- Fixed hex opcode zero-padding for opcodes `< 0x10` (e.g. `'01'`, `'0a'`, `'0f'`).
- Fixed crashes when parsing short, non-`0x30`, Battle.net, or malformed UDP packets in `Message` and `Broadcast.find_games`.
- Fixed `game_map_name` crashing on missing NUL terminator, mishandling NUL at offset 0, and losing UTF-8 encoding.
- Fixed binary byte slicing vs. character slicing for `game_type_code` and `game_name`, and dynamically located `game_password` before the StatString.
- Removed stray `puts "WARNING: ..."` output for unknown/unprocessed opcodes.
- Fixed missing `require 'stringio'` when requiring `wc3_protocol/message` standalone.
- Fixed `Broadcast.find_games` socket leaks on exceptions, `version` parsing for strings like `'1.27.1'` or `'1.27a'`, `ArgumentError` validation for `game_type`/`version`/`port`/`timeout`, and ineffective `private` on class methods.

## [0.0.3] - 2023-11-01

### Fixed

- Cut decoded map name at NUL termination byte.

## [0.0.2] - 2023-11-01

### Fixed

- Close UDP socket after searching for open games.

## [0.0.1] - 2023-10-21

### Added

- Initial LAN UDP broadcast client and `0x30` game info parser.

[0.2.0]: https://github.com/magynhard/wc3_protocol/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/magynhard/wc3_protocol/compare/4cde243...v0.1.0
