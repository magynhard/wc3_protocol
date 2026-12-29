# Repository Instructions

## Setup And Checks

- Run `rm -f Gemfile.lock && bundle install --local` if local gem versions differ from an existing lockfile (`Gemfile.lock` is gitignored).
- Run all specs once with `bundle exec rspec --order rand` (or `bundle exec rake test`).
- Validate the optional RBS signatures with `bundle exec rake rbs`.
- There are no configured lint or formatter scripts.

## Architecture And Tests

- `lib/wc3_protocol.rb` loads the library and provides `Wc3Protocol.find_games`.
- `lib/wc3_protocol/errors.rb` defines `Wc3Protocol::Error` and `Wc3Protocol::ParseError`.
- `lib/wc3_protocol/protocol.rb` holds frozen protocol constants and wire-format helpers (`normalize_game_type`, `parse_version`, `encode_stat_string`, `decode_stat_string`, `build_lan_game_query`).
- `lib/wc3_protocol/message.rb` parses raw binary packets (`0x2F`, `0x30`, `0x31`, `0x32`, `0x33` bodies; header fields for other opcodes). It must remain self-contained when required directly.
- `lib/wc3_protocol/server_info.rb` wraps a LAN `:GAME_INFORMATION` (`0x30`) `Message` with value equality, `to_h`, `to_json(*args)`, and `to_s`.
- `lib/wc3_protocol/broadcast.rb` performs thread-safe UDP discovery using `IO.select`, `recvfrom_nonblock`, and a monotonic deadline without global socket state.
- Optional RBS type signatures live in `sig/wc3_protocol.rbs`. Keep them in sync when changing the public API.
- Tests live in `spec/` and use an ephemeral-port loopback `MockWc3Server` (`spec/support/mock_wc3_server.rb`) so no live LAN traffic or port `6112` binding is required.

## Generated And Packaging Files

- `wc3_protocol.gemspec` packages tracked files via `git ls-files -z`, excluding `spec/`, `bin/`, dotfiles, `Gemfile`, `Rakefile`, `AGENTS.md`, `.gem` archives, and `doc/*.pdf` while keeping `doc/_assets/` logo assets and `sig/wc3_protocol.rbs`.
- `doc/Warcraft III Game Packet Specs.pdf` stays tracked in Git for reference but is excluded from built `.gem` packages.
- Build locally with `gem build wc3_protocol.gemspec`.
