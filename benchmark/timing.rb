# frozen_string_literal: true

require 'fileutils'
require 'json'
require 'open3'
require 'rbconfig'
require 'zxcvbn'
require_relative 'environment'

# Measures the cost of loading the library and building a tester, and the time
# and allocations of scoring each of a fixed set of passwords. Prints the
# results beside a saved baseline when there is one.
#
#   ruby -Ilib benchmark/timing.rb          # measure, and compare with the baseline if saved
#   ruby -Ilib benchmark/timing.rb --save   # measure, and save the results as the baseline
#
# Add --yjit, or --zjit on Ruby 4.0 and later, to the ruby command to measure under that JIT.
class TimingBenchmark
  # Where --save writes the results, and where later runs read them back.
  BASELINE_PATH = File.expand_path('../tmp/benchmark/timing.json', __dir__)

  # A named password to score, with the user inputs passed alongside it.
  Case = Struct.new(:name, :password, :user_inputs)

  # Returns a random lowercase alphanumeric password, the same on every run.
  def self.random_password(length)
    random = Random.new(length)
    chars = [*'a'..'z', *'0'..'9']
    Array.new(length) { chars.sample(random:) }.join
  end

  # The passwords measured: short, everyday shapes first, then long inputs that
  # are slow to score.
  CASES = [
    Case.new('common password', 'password', []),
    Case.new('word, l33t', 'P@ssw0rd!', []),
    Case.new('word and year', 'Summer2019!', []),
    Case.new('word, l33t and digits', 'Tr0ub4dour&3', []),
    Case.new('with user inputs', 'Tr0ub4dour&3', %w[orien envato troubadour example.com]),
    Case.new('passphrase', 'correct horse battery staple', []),
    Case.new('random printable', 'x7#Kq9!mZ2$vL4@p', []),
    Case.new('many l33t characters', 'p@$$w0rd1!|7+3', []),
    Case.new('digits', '31415926535897932384', []),
    Case.new('long random printable', 'gT7$kP2!xQ9@mZ4#vL8%nB3^wR6&yH1*cJ5(dF0)sA7_eU2+iO9-pK4=lM8~qW3?', []),
    Case.new('long random printable, Latin-1',
             'gT7$kP2!xQ9@mZ4#vL8%nB3^wR6&yH1*cJ5(dF0)sA7_eU2+iO9-pK4=lM8~qW3?é'.encode('ISO-8859-1'), []),
    Case.new('long words', 'thequickbrownfoxjumpsoverthelazydogandthenrunsawayintotheforest!', []),
    Case.new('long random alphanumeric', random_password(256), []),
    Case.new('long repeat', 'ab' * 128, []),
    Case.new('long repeat of l33t characters', '1!|7' * 32, []),
    Case.new('long repeat of l33t characters, with user inputs', '1!|7' * 32, %w[orien envato example.com])
  ].freeze

  # Approximate duration of each measurement batch, in seconds.
  BATCH_SECONDS = 0.1

  # Batches timed per password.
  BATCHES = 5

  # The longest password the tester accepts.
  MAX_LENGTH = 256

  # Tester builds timed, in fresh processes and in this one.
  BUILDS = 3

  # The library's directory, loaded by the fresh processes.
  LIB_PATH = File.expand_path('../lib', __dir__)

  # Run in a fresh process: loads the library, builds a tester, and prints the
  # time, allocations and memory retained, measured from before the library loads.
  LOAD_SCRIPT = <<~'RUBY'
    require 'json'
    require 'objspace'
    GC.start
    memory_before = ObjectSpace.memsize_of_all
    allocations_before = GC.stat(:total_allocated_objects)
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    require 'zxcvbn'
    tester = Zxcvbn.tester_builder.max_password_length(Integer(ARGV[0])).build
    seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
    allocations = GC.stat(:total_allocated_objects) - allocations_before
    GC.start
    bytes = ObjectSpace.memsize_of_all - memory_before
    print JSON.generate('seconds' => seconds, 'allocations' => allocations, 'bytes' => bytes) if tester
  RUBY

  # @param save [Boolean] whether to save the results as the baseline instead of comparing
  # @param baseline_path [String] the baseline file to write or read
  def initialize(save:, baseline_path: BASELINE_PATH)
    @save = save
    @baseline_path = baseline_path
    @baseline = JSON.parse(File.read(baseline_path, encoding: Encoding::UTF_8)) if !save && File.exist?(baseline_path)
  end

  # Measures, prints the results, and saves them as the baseline when asked.
  # @return [void]
  def run
    results = { 'environment' => BenchmarkEnvironment.describe, 'build' => measure_build, 'calls' => measure_calls }
    report(results)
    save(results) if @save
  end

  # Prints the results beside the baseline's, with the environment of each run.
  # @param results [Hash] as {run} measures them
  # @return [void]
  def report(results)
    if @save
      BenchmarkEnvironment.report_save(results['environment'])
    elsif @baseline
      BenchmarkEnvironment.report_compare(@baseline['environment'], results['environment'])
      untimed = CASES.reject { |kase| baseline_call(kase) }.map(&:name)
      puts "Warning: the baseline did not time the same password for: #{untimed.join(', ')}." if untimed.any?
    else
      puts "Current:  #{BenchmarkEnvironment.summary(results['environment'])}"
    end
    puts
    print_build(results['build'])
    puts
    print_calls(results['calls'])
  end

  private

  # Loads the library and builds a tester in {BUILDS} fresh processes, so that
  # nothing cached in this process or at load time can hide what every process
  # pays, and reports the fastest. Then builds {BUILDS} testers in this process
  # and reports the fastest of those.
  def measure_build
    loads = Array.new(BUILDS) { measure_load }
    fastest_load = loads.min_by { |load| load['seconds'] }
    builds = Array.new(BUILDS) { elapsed { @tester = build_tester } }
    {
      'load_seconds' => fastest_load['seconds'], 'load_allocations' => fastest_load['allocations'],
      'load_bytes' => fastest_load['bytes'], 'build_seconds' => builds.min
    }
  end

  # @return [Hash{String => Numeric}] the seconds, allocations and bytes retained
  #   by loading the library and building a tester in a fresh process
  def measure_load
    output, status = Open3.capture2(RbConfig.ruby, '-I', LIB_PATH, '-e', LOAD_SCRIPT, MAX_LENGTH.to_s)
    raise "Measuring a fresh load failed: #{status}" unless status.success?

    JSON.parse(output)
  end

  def build_tester
    Zxcvbn.tester_builder.max_password_length(MAX_LENGTH).build
  end

  def measure_calls
    CASES.each { |kase| score(kase) }
    CASES.to_h { |kase| [kase.name, measure_call(kase)] }
  end

  # Scores the same password repeatedly, so the figures are for warm calls:
  # with a cache keyed on the password, they time the cache hit. Reports the
  # fastest batch's time per call, to reduce noise, and allocations averaged
  # over all batches.
  def measure_call(kase)
    iterations = (BATCH_SECONDS / elapsed { score(kase) }).ceil.clamp(1, nil)
    allocations_before = GC.stat(:total_allocated_objects)
    seconds = Array.new(BATCHES) { elapsed { iterations.times { score(kase) } } }.min
    allocations = (GC.stat(:total_allocated_objects) - allocations_before) / (iterations * BATCHES)
    {
      'password' => kase.password, 'encoding' => kase.password.encoding.name, 'user_inputs' => kase.user_inputs,
      'seconds' => seconds / iterations, 'allocations' => allocations
    }
  end

  def score(kase)
    @tester.test(kase.password, kase.user_inputs)
  end

  def elapsed
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
    Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
  end

  def print_build(build)
    base = @baseline&.dig('build') || {}
    puts 'Loading the library and building a tester'
    print_row('', 'current', 'baseline', '')
    [
      ['time, fresh process', 'load_seconds', method(:duration)],
      ['allocations, fresh process', 'load_allocations', method(:count)],
      ['memory retained, fresh process', 'load_bytes', method(:megabytes)],
      ['time, building again', 'build_seconds', method(:duration)]
    ].each do |label, key, formatter|
      current = build[key]
      baseline = base[key]
      print_row(label, formatter.call(current), baseline && formatter.call(baseline),
                baseline && change(baseline, current))
    end
  end

  def print_calls(calls)
    puts 'Scoring a password: time and allocations per call, scoring the same password repeatedly'
    print_row('', 'current', 'baseline', '', 'allocations', 'baseline')
    CASES.each do |kase|
      current = calls[kase.name]
      base = baseline_call(kase)
      print_row("#{kase.name} (#{kase.password.length})", duration(current['seconds']),
                base && duration(base['seconds']), base && change(base['seconds'], current['seconds']),
                count(current['allocations']), base && count(base['allocations']))
    end
  end

  # @return [Hash, nil] the baseline's timing of the case, or nil when the
  #   baseline didn't time this password, in this encoding, with these user inputs
  def baseline_call(kase)
    base = @baseline&.dig('calls', kase.name)
    base if base && same_password?(base, kase.password) && base['user_inputs'] == kase.user_inputs
  end

  # Whether the baseline timed password. JSON holds the baseline's password as UTF-8, so its encoding
  # is saved beside it; a baseline saved before that was recorded timed only UTF-8 passwords.
  def same_password?(base, password)
    base.fetch('encoding', 'UTF-8') == password.encoding.name &&
      base['password'] == password.encode(Encoding::UTF_8)
  end

  def print_row(label, *columns)
    puts label.ljust(38) + columns.map { |column| (column || '-').rjust(13) }.join
  end

  def duration(seconds)
    return format('%.0f µs', seconds * 1e6) if seconds < 1e-3
    return format('%.1f ms', seconds * 1e3) if seconds < 1

    format('%.2f s', seconds)
  end

  def count(number)
    number.to_s.reverse.scan(/\d{1,3}/).join(',').reverse
  end

  def megabytes(bytes)
    format('%.1f MB', bytes / 1_048_576.0)
  end

  def change(baseline, current)
    format('%.2fx', current.to_f / baseline)
  end

  def save(results)
    FileUtils.mkdir_p(File.dirname(@baseline_path))
    File.write(@baseline_path, JSON.pretty_generate(results), encoding: Encoding::UTF_8)
    puts
    puts "Saved as the baseline: #{@baseline_path}"
  end
end

TimingBenchmark.new(save: ARGV.include?('--save')).run if $PROGRAM_NAME == __FILE__
