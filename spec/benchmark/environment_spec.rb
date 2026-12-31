# frozen_string_literal: true

require 'spec_helper'
require_relative '../../benchmark/environment'

RSpec.describe BenchmarkEnvironment do
  include OutputHelpers

  clean = { 'commit' => 'abc1234', 'uncommitted_changes' => false, 'ruby' => 'Ruby 4.1.0, YJIT' }

  describe '.warnings' do
    same_code = 'the baseline and this run are the same code, so this compares the code with itself.'
    dirty_baseline = 'the baseline was saved with uncommitted changes.'
    other_ruby = 'the baseline ran on a different Ruby or JIT.'

    {
      'different commits' => [clean.merge('commit' => 'def5678'), clean, []],
      'the same clean commit' => [clean, clean, [same_code]],
      'a baseline with uncommitted changes' => [clean.merge('uncommitted_changes' => true), clean, [dirty_baseline]],
      'a run with uncommitted changes' => [clean, clean.merge('uncommitted_changes' => true), []],
      'unknown uncommitted changes' => [clean.merge('uncommitted_changes' => nil), clean, []],
      'a different Ruby or JIT' => [clean.merge('commit' => 'def5678', 'ruby' => 'Ruby 4.1.0, no JIT'), clean,
                                    [other_ruby]],
      'a baseline without an environment' => [{}, clean, [other_ruby]]
    }.each do |description, (baseline, current, expected)|
      it "warns as expected for #{description}" do
        expect(described_class.warnings(baseline, current)).to eq(expected)
      end
    end
  end

  describe '.describe' do
    before { allow(described_class).to receive(:git).with('rev-parse', 'HEAD').and_return('abc1234def') }

    it 'records a clean tree as having no uncommitted changes' do
      allow(described_class).to receive(:git).with('status', '--porcelain', '--', 'lib', 'data', 'benchmark')
                                             .and_return('')
      expect(described_class.describe).to include('commit' => 'abc1234def', 'uncommitted_changes' => false)
    end

    it 'records changes git reports as uncommitted changes' do
      allow(described_class).to receive(:git).with('status', '--porcelain', '--', 'lib', 'data', 'benchmark')
                                             .and_return(' M lib/zxcvbn.rb')
      expect(described_class.describe).to include('uncommitted_changes' => true)
    end

    it 'records the commit and uncommitted changes as unknown when git fails' do
      allow(described_class).to receive(:git).and_return(nil)
      expect(described_class.describe).to include('commit' => nil, 'uncommitted_changes' => nil)
    end
  end

  describe '.report_compare' do
    it 'reports a baseline saved without an environment as unknown' do
      _result, output = capture_stdout { described_class.report_compare(nil, clean) }
      expect(output).to include('Baseline: unknown Ruby, unknown commit')
    end
  end

  describe '.summary' do
    it 'shortens the commit, and says when uncommitted changes are unknown' do
      environment = { 'commit' => '0123456789abcdef', 'uncommitted_changes' => nil, 'ruby' => 'Ruby 4.1.0, YJIT' }
      expect(described_class.summary(environment)).to eq('Ruby 4.1.0, YJIT, 0123456789ab, uncommitted changes unknown')
    end

    it 'names the directories with uncommitted changes' do
      expect(described_class.summary(clean.merge('uncommitted_changes' => true)))
        .to end_with('with uncommitted changes in lib/, data/ or benchmark/')
    end
  end
end
