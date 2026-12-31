# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require_relative '../../benchmark/scores'

RSpec.describe ScoresBenchmark do
  include OutputHelpers

  let!(:dir) { Dir.mktmpdir }
  let(:baseline_path) { File.join(dir, 'scores.tsv') }
  let(:corpus) do
    [
      ['password', []], ['Tr0ub4dour&3', %w[troubadour]], ['mju7ytgb', []], ['', []], ['pässwörd', []],
      ['correct', %w[ΣΟΦΟΣ]], [TimingBenchmark.random_password(256), []]
    ]
  end

  before do
    allow(Time).to receive(:now).and_return(Time.new(2026, 6, 1))
    allow(BenchmarkEnvironment).to receive(:describe)
      .and_return('commit' => 'abc1234', 'uncommitted_changes' => false, 'ruby' => 'Ruby 4.1.0, no JIT')
  end

  after { FileUtils.remove_entry(dir) }

  def run_benchmark(save:, corpus: self.corpus)
    capture_stdout { described_class.new(save:, baseline_path:, corpus:).run }
  end

  # @return [Array(Hash, Hash{String => Hash})] the saved header, and each password's fields
  def read_baseline
    header, *lines = File.readlines(baseline_path, chomp: true)
    results = lines.to_h { |line| line.split("\t", 2) }
    [JSON.parse(header), results.transform_values { |fields| Marshal.load(fields.unpack1('m0')) }] # rubocop:disable Security/MarshalLoad
  end

  def write_baseline(header, results)
    lines = results.map { |key, fields| "#{key}\t#{[Marshal.dump(fields)].pack('m0')}" }
    File.write(baseline_path, [JSON.generate(header), *lines].join("\n"))
  end

  # Rewrites the saved baseline: the block receives the header and each password's fields, and changes them in place.
  def edit_baseline
    header, results = read_baseline
    yield header, results
    write_baseline(header, results)
  end

  def fields_of(results, password)
    results.find { |key, _fields| JSON.parse(key).first == password }.last
  end

  it 'fails when no baseline is saved' do
    result, output = run_benchmark(save: false)
    expect(result).to be(false)
    expect(output).to include('No baseline')
  end

  it 'saves the baseline, recording every field of the score but the password and the time taken' do
    result, output = run_benchmark(save: true)
    expect(result).to be(true)
    expect(output).to include("Scored #{corpus.size} passwords. Saved as the baseline")
    header, results = read_baseline
    expect(header).to include('reference_year' => 2026, 'passwords' => corpus.size)
    expect(results.size).to eq(corpus.size)
    expect(fields_of(results, 'password').keys).to match_array(Zxcvbn::Score.members - %i[password calc_time])
    expect(Dir.children(dir)).to eq(['scores.tsv'])
  end

  it "doesn't save when the year changes while scoring" do
    allow(Time).to receive(:now).and_return(Time.new(2026, 12, 31), Time.new(2027, 1, 1))
    result, output = run_benchmark(save: true)
    expect(result).to be(false)
    expect(output).to include('The year changed while scoring')
    expect(File).not_to exist(baseline_path)
  end

  context 'with a saved baseline' do
    before { run_benchmark(save: true) }

    it 'passes when every score matches' do
      result, output = run_benchmark(save: false)
      expect(result).to be(true)
      expect(output).to include("Scored the baseline's #{corpus.size} passwords: 0 differ.")
    end

    it 'fails, and prints the field, when a value in a match differs' do
      edit_baseline { |_header, results| fields_of(results, 'password')[:sequence].first[:guesses] += 1 }
      result, output = run_benchmark(save: false)
      expect(result).to be(false)
      expect(output).to include('1 differ').and include("  sequence\n")
    end

    it 'fails when only a type differs' do
      edit_baseline do |_header, results|
        match = fields_of(results, 'password')[:sequence].first
        match[:pattern] = match[:pattern].to_sym
      end
      result, output = run_benchmark(save: false)
      expect(result).to be(false)
      expect(output).to include('1 differ').and include("  sequence\n").and include(':dictionary')
    end

    it 'prints a field only the baseline has' do
      edit_baseline { |_header, results| fields_of(results, 'password')[:removed_field] = 1 }
      result, output = run_benchmark(save: false)
      expect(result).to be(false)
      expect(output).to include('1 differ').and include('removed_field')
    end

    it 'prints the changed fields of the first five differing passwords only' do
      edit_baseline { |_header, results| results.each_value { |fields| fields[:score] += 1 } }
      result, output = run_benchmark(save: false)
      expect(result).to be(false)
      expect(output).to include("#{corpus.size} differ")
      expect(output.scan(/, user inputs /).size).to eq(described_class::MISMATCHES_SHOWN)
    end

    it 'finds each password by its key as saved' do
      lines = File.readlines(baseline_path)
      File.write(baseline_path, lines.map { |line| line.sub('["password",[]]', '[ "password", [] ]') }.join)
      result, output = run_benchmark(save: false)
      expect(result).to be(true)
      expect(output).to include('0 differ')
    end

    it 'fails when the year differs from the baseline' do
      edit_baseline { |header, _results| header['reference_year'] -= 1 }
      result, output = run_benchmark(save: false)
      expect(result).to be(false)
      expect(output).to include('changed since the baseline was saved')
    end

    it 'fails when the year changes while scoring' do
      allow(Time).to receive(:now).and_return(Time.new(2026, 12, 31), Time.new(2027, 1, 1))
      result, output = run_benchmark(save: false)
      expect(result).to be(false)
      expect(output).to include('The year changed while scoring')
    end

    it 'fails when the baseline is missing passwords' do
      edit_baseline { |_header, results| results.shift }
      result, output = run_benchmark(save: false)
      expect(result).to be(false)
      expect(output).to include("holds #{corpus.size - 1} of #{corpus.size} passwords")
    end

    it 'fails when the baseline holds no passwords' do
      edit_baseline { |header, results| results.clear && header['passwords'] = 0 }
      result, output = run_benchmark(save: false)
      expect(result).to be(false)
      expect(output).to include('holds 0 of 0 passwords')
    end

    it 'scores passwords the current corpus no longer has' do
      result, output = run_benchmark(save: false, corpus: corpus.first(1))
      expect(result).to be(true)
      expect(output).to include("Scored the baseline's #{corpus.size} passwords: 0 differ.")
    end

    it 'reports, and passes over, passwords the baseline lacks' do
      result, output = run_benchmark(save: false, corpus: corpus + [['correct horse battery staple', []]])
      expect(result).to be(true)
      expect(output).to include('0 differ.').and include('1 passwords in the current corpus are not in the baseline')
    end

    it "still compares when the current corpus can't be generated" do
      stub_const("#{described_class}::FREQUENCY_LISTS_PATH", File.join(dir, 'missing'))
      result, output = run_benchmark(save: false, corpus: nil)
      expect(result).to be(true)
      expect(output).to include('0 differ.').and include("Couldn't generate the current corpus")
    end
  end
end
