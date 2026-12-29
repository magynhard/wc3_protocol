# frozen_string_literal: true

lib = File.expand_path('lib', __dir__)
$LOAD_PATH.unshift(lib) unless $LOAD_PATH.include?(lib)
require 'wc3_protocol/version'

Gem::Specification.new do |spec|
  spec.name          = 'wc3_protocol'
  spec.version       = Wc3Protocol::VERSION
  spec.authors       = ['Matthäus J. N. Beyrle']
  spec.email         = ['wc3_protocol.gemspec@mail.magynhard.de']

  spec.summary       = 'Find and retrieve information about Warcraft III games on LAN'
  spec.description   = 'Pure-Ruby Warcraft III LAN UDP discovery and packet parser supporting 0x2F queries and 0x30/0x31/0x32/0x33 responses.'
  spec.homepage      = 'https://github.com/magynhard/wc3_protocol'
  spec.license       = 'MIT'

  spec.metadata['allowed_push_host'] = 'https://rubygems.org'
  spec.metadata['source_code_uri']   = 'https://github.com/magynhard/wc3_protocol'
  spec.metadata['changelog_uri']     = 'https://github.com/magynhard/wc3_protocol/blob/master/CHANGELOG.md'
  spec.metadata['bug_tracker_uri']   = 'https://github.com/magynhard/wc3_protocol/issues'
  spec.metadata['documentation_uri'] = 'https://www.rubydoc.info/gems/wc3_protocol'

  spec.files = `git ls-files -z`.split("\x0").reject do |f|
    f.match?(%r{^(?:test|spec|features|bin)/}) ||
      f.match?(%r{^\.}) ||
      f.match?(%r{^(?:Gemfile|Rakefile|AGENTS\.md)$}) ||
      f.match?(%r{\.gem$}) ||
      f.match?(%r{^doc/.*\.pdf$})
  end

  spec.bindir        = 'exe'
  spec.executables   = spec.files.grep(%r{^exe/}) { |f| File.basename(f) }
  spec.require_paths = ['lib']

  spec.required_ruby_version = '>= 3.0.0'

  spec.add_development_dependency 'bundler', '~> 2.0'
  spec.add_development_dependency 'rake',    '~> 13.0'
  spec.add_development_dependency 'rspec',   '~> 3.0'
end
