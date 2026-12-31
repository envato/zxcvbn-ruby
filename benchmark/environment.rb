# frozen_string_literal: true

require 'open3'

# Records which code and which Ruby a benchmark ran on, and warns when a
# baseline and the current run differ in a way that skews the comparison.
module BenchmarkEnvironment
  # The repository root.
  ROOT = File.expand_path('..', __dir__)

  # Directories whose uncommitted changes would make a run differ from its commit.
  SOURCE_PATHS = %w[lib data benchmark].freeze

  module_function

  # @return [Hash{String => Object}] the full commit SHA and whether
  #   {SOURCE_PATHS} have uncommitted changes, each nil when git fails; and the
  #   Ruby and JIT
  def describe
    status = git('status', '--porcelain', '--', *SOURCE_PATHS)
    {
      'commit' => git('rev-parse', 'HEAD'),
      'uncommitted_changes' => status && !status.empty?,
      'ruby' => ruby
    }
  end

  # Prints the environment of the run being saved, with a warning when it
  # includes uncommitted changes.
  # @param current [Hash] from {describe}
  # @return [void]
  def report_save(current)
    puts "Saving: #{summary(current)}"
    return unless current['uncommitted_changes']

    puts "Warning: #{source_paths} has uncommitted changes, so this baseline does not match its commit. " \
         'Commit or stash them, then save again.'
  end

  # Prints both environments, with a warning for each difference that skews
  # the comparison.
  # @param baseline [Hash, nil] from {describe}, as the baseline saved it
  # @param current [Hash] from {describe}
  # @return [void]
  def report_compare(baseline, current)
    baseline = {} unless baseline.is_a?(Hash)
    puts "Current:  #{summary(current)}"
    puts "Baseline: #{summary(baseline)}"
    warnings(baseline, current).each { |warning| puts "Warning: #{warning}" }
  end

  # @return [String] one line naming the Ruby, the commit and any uncommitted changes
  def summary(environment)
    commit = environment['commit']&.slice(0, 12) || 'unknown commit'
    changes = case environment['uncommitted_changes']
              when true then " with uncommitted changes in #{source_paths}"
              when nil then ', uncommitted changes unknown'
              else ''
              end
    "#{environment['ruby'] || 'unknown Ruby'}, #{commit}#{changes}"
  end

  # @return [Array<String>] a sentence for each difference between the two
  #   environments that skews the comparison
  def warnings(baseline, current)
    warnings = []
    warnings << 'the baseline was saved with uncommitted changes.' if baseline['uncommitted_changes']
    if baseline['commit'] && baseline['commit'] == current['commit'] &&
       baseline['uncommitted_changes'] == false && current['uncommitted_changes'] == false
      warnings << 'the baseline and this run are the same code, so this compares the code with itself.'
    end
    warnings << 'the baseline ran on a different Ruby or JIT.' if baseline['ruby'] != current['ruby']
    warnings
  end

  # @return [String] the Ruby engine and version, and the JIT in use
  def ruby
    jit = defined?(RubyVM) && %w[YJIT ZJIT].find do |name|
      RubyVM.const_defined?(name) && RubyVM.const_get(name).enabled?
    end
    engine = "Ruby #{RUBY_VERSION}"
    engine = "#{RUBY_ENGINE} #{RUBY_ENGINE_VERSION} (#{engine})" unless RUBY_ENGINE == 'ruby'
    "#{engine}, #{jit || 'no JIT'}"
  end

  # @return [String] {SOURCE_PATHS} for a message, as in "lib/, data/ or benchmark/"
  def source_paths
    *others, last = SOURCE_PATHS.map { |path| "#{path}/" }
    "#{others.join(', ')} or #{last}"
  end

  # Runs git in {ROOT}.
  # @return [String, nil] its output, or nil when git fails
  def git(*args)
    output, status = Open3.capture2('git', *args, chdir: ROOT, err: File::NULL)
    status.success? ? output.strip : nil
  rescue SystemCallError
    nil
  end
end
