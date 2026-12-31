# frozen_string_literal: true

require 'bundler/gem_tasks'
require 'bundler/setup'
require 'rspec/core/rake_task'
require 'rubocop/rake_task'

RSpec::Core::RakeTask.new('spec')
RuboCop::RakeTask.new('rubocop')

begin
  require 'rbs/cli'

  namespace :rbs do
    desc 'Validate RBS type signatures'
    task :validate do
      sh 'rbs -I sig validate'
    end

    desc 'Run RBS runtime type checker with RSpec'
    task :test do
      sh "rbs -I sig test --target 'Zxcvbn::*' rspec --tag '~no_rbs'"
    end

    desc 'List RBS types'
    task :list do
      sh 'rbs -I sig list | grep Zxcvbn'
    end

    desc 'Check RBS syntax'
    task :parse do
      sh 'rbs -I sig parse sig/**/*.rbs'
    end
  end
rescue LoadError
  # RBS is not available
end

task default: %i[spec rubocop rbs:validate]

namespace :benchmark do
  desc 'Save the scores and timings of the current code as the baseline for later runs'
  task :baseline do
    ruby '-Ilib', 'benchmark/scores.rb', '--save'
    ruby '-Ilib', 'benchmark/timing.rb', '--save'
  end

  desc "Check that the baseline's passwords score the same as when it was saved"
  task :scores do
    ruby '-Ilib', 'benchmark/scores.rb'
  end

  desc 'Measure loading and building a tester, and per-call time, beside the baseline when one is saved'
  task :timing do
    ruby '-Ilib', 'benchmark/timing.rb'
  end
end

desc 'Check scores against the baseline; when they match, measure performance'
task benchmark: %i[benchmark:scores benchmark:timing]

task :console do
  require 'zxcvbn'
  require 'irb'
  ARGV.clear
  IRB.start
  1
end
