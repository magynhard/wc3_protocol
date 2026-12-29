# frozen_string_literal: true

require 'bundler/gem_tasks'
require 'rspec/core/rake_task'

RSpec::Core::RakeTask.new(:spec)

task default: :spec
task test: :spec

desc 'Validate RBS type signatures'
task :rbs do
  Bundler.with_unbundled_env do
    sh('rbs', '-I', 'sig', 'validate')
  end
end
