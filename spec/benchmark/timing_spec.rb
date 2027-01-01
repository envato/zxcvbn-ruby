# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require_relative '../../benchmark/timing'

RSpec.describe TimingBenchmark do
  include OutputHelpers

  let!(:dir) { Dir.mktmpdir }
  let(:baseline_path) { File.join(dir, 'timing.json') }
  let(:environment) { { 'commit' => 'abc1234', 'uncommitted_changes' => false, 'ruby' => 'Ruby 4.1.0, no JIT' } }
  let(:build) do
    { 'load_seconds' => 0.2, 'load_allocations' => 1_000, 'load_bytes' => 2_097_152, 'build_seconds' => 0.1 }
  end
  let(:calls) do
    described_class::CASES.to_h do |kase|
      [kase.name, { 'password' => kase.password, 'encoding' => kase.password.encoding.name,
                    'user_inputs' => kase.user_inputs, 'seconds' => 0.002, 'allocations' => 100 }]
    end
  end
  let(:results) { { 'environment' => environment, 'build' => build, 'calls' => calls } }

  after { FileUtils.remove_entry(dir) }

  def report(save: false)
    _result, output = capture_stdout { described_class.new(save:, baseline_path:).report(results) }
    output.lines.map(&:rstrip)
  end

  def row(lines, label)
    lines.find { |line| line.start_with?(label) }.split(/\s{2,}/)
  end

  context 'without a baseline' do
    it 'prints the current results with empty baseline columns' do
      lines = report
      expect(row(lines, 'time, fresh process')).to eq(['time, fresh process', '200.0 ms', '-', '-'])
      expect(row(lines, 'common password (8)')).to eq(['common password (8)', '2.0 ms', '-', '-', '100', '-'])
    end
  end

  context 'with a baseline' do
    before do
      baseline_calls = calls.merge('digits' => calls['digits'].merge('password' => '123'))
      baseline_build = build.merge('load_seconds' => 0.4).except('build_seconds')
      File.write(baseline_path, JSON.generate(results.merge('build' => baseline_build, 'calls' => baseline_calls)))
    end

    it 'prints the baseline and the ratio beside each result' do
      lines = report
      expect(row(lines, 'time, fresh process')).to eq(['time, fresh process', '200.0 ms', '400.0 ms', '0.50x'])
      expect(row(lines, 'memory retained, fresh process')).to eq(['memory retained, fresh process', '2.0 MB', '2.0 MB',
                                                                  '1.00x'])
      expect(row(lines, 'common password (8)'))
        .to eq(['common password (8)', '2.0 ms', '2.0 ms', '1.00x', '100', '100'])
    end

    it 'leaves the baseline columns empty for a figure the baseline lacks' do
      expect(row(report, 'time, building again')).to eq(['time, building again', '100.0 ms', '-', '-'])
    end

    it 'leaves the baseline columns empty, and warns, for a password the baseline timed differently' do
      lines = report
      expect(lines).to include('Warning: the baseline did not time the same password for: digits.')
      expect(row(lines, 'digits (20)')).to eq(['digits (20)', '2.0 ms', '-', '-', '100', '-'])
    end

    it 'compares a password in another encoding with the baseline of the same password and encoding' do
      expect(row(report, 'long random printable, Latin-1 (65)'))
        .to eq(['long random printable, Latin-1 (65)', '2.0 ms', '2.0 ms', '1.00x', '100', '100'])
    end
  end

  context 'with a baseline saved before encodings were recorded' do
    before do
      baseline_calls = calls.transform_values { |call| call.except('encoding') }
      File.write(baseline_path, JSON.generate(results.merge('calls' => baseline_calls)))
    end

    it 'compares the UTF-8 passwords with it' do
      expect(row(report, 'common password (8)'))
        .to eq(['common password (8)', '2.0 ms', '2.0 ms', '1.00x', '100', '100'])
    end

    it 'warns for a password in another encoding, which it did not time' do
      expect(report).to include('Warning: the baseline did not time the same password for: ' \
                                'long random printable, Latin-1.')
    end
  end

  it "doesn't read the baseline it is saving over" do
    File.write(baseline_path, 'not JSON')
    lines = report(save: true)
    expect(lines.first).to start_with('Saving: ')
    expect(row(lines, 'time, fresh process')).to eq(['time, fresh process', '200.0 ms', '-', '-'])
  end
end
