<div align="center">
  <img src="doc/_assets/logo.png" alt="wc3_protocol logo" width="160">
</div>

# wc3_protocol

[![Gem](https://img.shields.io/gem/v/wc3_protocol?color=default&style=plastic&logo=ruby&logoColor=red)](https://rubygems.org/gems/wc3_protocol)
![downloads](https://img.shields.io/gem/dt/wc3_protocol?color=blue&style=plastic)
[![License: MIT](https://img.shields.io/badge/License-MIT-gold.svg?style=plastic&logo=mit)](LICENSE)

> Pure-Ruby gem to find and retrieve information about Warcraft III games on LAN

Zero runtime dependencies. Works on Ruby `>= 3.0.0`, includes thread-safe UDP discovery, full LAN UDP packet decoding (`0x2F`, `0x30`, `0x31`, `0x32`, `0x33`), and optional RBS type signatures.

# Contents

* [Installation](#installation)
* [Usage](#usage)
* [Protocol & Message Helpers](#protocol)
* [ServerInfo Attributes & Methods](#server-info)
* [Error Handling](#errors)
* [RBS Types](#rbs)
* [Documentation](#documentation)
* [Contributing](#contributing)

<a name="installation"></a>
## Installation

Add this line to your application's `Gemfile`:

```ruby
gem 'wc3_protocol'
```

And then execute:

```bash
bundle install
```

Or install it directly:

```bash
gem install wc3_protocol
```

<a name="usage"></a>
## Usage

### Find games on LAN

```ruby
require 'wc3_protocol'

# Discovers all TFT and ROC games across versions 1.27..1.36 on a single socket
games = Wc3Protocol.find_games
# => [Wc3Protocol::ServerInfo, ...]

# Filter to a single version/type, arrays, ranges, or :all
games = Wc3Protocol.find_games(
  port: 6112,                           # target UDP port
  version: 27..31,                      # single ('1.27', '1.27a', 27), Array, Range, or :all
  game_type: %w[TFT ROC],               # single ('TFT', 'ROC', 'W3XP', 'WAR3'), Array, or :all
  timeout: 1.0,                         # single listen window in seconds
  broadcast_address: '255.255.255.255', # subnet broadcast or unicast host IP
  bind_address: '0.0.0.0',              # local interface address
  bind_port: 0                          # ephemeral local port avoids EADDRINUSE with WC3
)

games.each do |g|
  puts '=================================================='
  puts "Found game on #{g.remote_address}:#{g.game_port}"
  puts
  puts "Type: #{g.game_type}"
  puts "Version: #{g.game_version}"
  puts "Name: #{g.name}"
  puts "Host: #{g.host_name}"
  puts "Map: #{g.map_name}"
  puts "Players: #{g.taken_slots}/#{g.max_slots}"
end
```

`Wc3Protocol::Broadcast.find_games(...)` accepts the exact same keyword arguments, sends all deduplicated `(version, game_type)` `0x2F` queries over one UDP socket within a single `timeout` window, and deduplicates responses by `[remote_address, game_port, game_id, game_type_code, game_version]` (keeping the latest snapshot). Using `bind_port: 0` avoids `Errno::EADDRINUSE` and receives direct replies to `0x2F`, though it will not receive unsolicited periodic broadcasts sent only to `255.255.255.255:6112`.

<a name="protocol"></a>
## Protocol & Message Helpers

```ruby
# Build a 16-byte 0x2F LAN game query packet
query = Wc3Protocol::Protocol.build_lan_game_query(version: '1.27a', game_type: :tft)

# Parse any raw Warcraft III packet (LAN UDP 0x2F/0x30/0x31/0x32/0x33 or header-only)
msg = Wc3Protocol::Message.new(raw_msg: query)
msg.lan?          # => true
msg.battle_net?   # => false
msg.op_code       # => "2f"
msg.op_code_name  # => :LAN_GAME_QUERY
msg.game_type     # => "The Frozen Throne"
msg.game_version  # => "1.27"

# Encode / decode Warcraft III StatString payloads
encoded = Wc3Protocol::Protocol.encode_stat_string("hello\x00world")
Wc3Protocol::Protocol.decode_stat_string(encoded) # => "hello\x00world"
```

<a name="server-info"></a>
## `Wc3Protocol::ServerInfo`

Attributes: `name`, `taken_slots`, `max_slots`, `remaining_slots`, `player_slots`, `computer_or_closed_slots`, `map_name`, `map_path`, `map_width`, `map_height`, `map_checksum`, `map_sha1`, `host_name`, `game_id`, `game_type`, `game_version`, `game_flags`, `game_settings`, `uptime_seconds`, `game_port`, `remote_address`, `remote_port`.

Helpers: `#to_h`, `#to_json(*args)`, `#==` / `#eql?` / `#hash`, and `#to_s`.

<a name="errors"></a>
## Error Handling

* `Wc3Protocol::Error < StandardError` — base gem error class.
* `Wc3Protocol::ParseError < Wc3Protocol::Error` — raised by `Wc3Protocol::Message.new` on truncated or malformed packets (silently ignored as noise during `Broadcast.find_games`).
* `ArgumentError` — raised on invalid `port`, `bind_port`, `timeout`, `broadcast_address`, `bind_address`, `version`, `game_type`, `game_id`, `Message.new`, `encode_stat_string`, `decode_stat_string`, or `ServerInfo.new` inputs.

<a name="rbs"></a>
## RBS Types

Optional RBS signatures live in `sig/wc3_protocol.rbs`. Validate them locally with:

```bash
bundle exec rake rbs
```

<a name="documentation"></a>
## Documentation

- RubyDoc: https://www.rubydoc.info/gems/wc3_protocol

<a name="contributing"></a>
## Contributing

Bug reports and pull requests are welcome on GitHub at https://github.com/magynhard/wc3_protocol. This project is intended to be a safe, welcoming space for collaboration, and contributors are expected to adhere to the [Contributor Covenant](https://contributor-covenant.org) code of conduct.
