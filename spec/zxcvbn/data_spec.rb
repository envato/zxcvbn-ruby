# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Zxcvbn::Data do
  include TrieHelpers

  let(:data) { described_class.new }

  describe '#initialize' do
    it 'loads all expected dictionaries' do
      expect(data.dictionary_tries.keys)
        .to eq(%w[english_wikipedia female_names male_names passwords surnames us_tv_and_film])
    end

    it 'keeps no ranked dictionary for the built-in lists' do
      expect(data.ranked_dictionaries).to eq({})
    end

    it 'loads adjacency graphs' do
      expect(data.adjacency_graphs).to be_a(Hash)
      expect(data.adjacency_graphs).not_to be_empty
    end

    it 'loads expected adjacency graphs' do
      expect(data.adjacency_graphs.keys).to include('qwerty', 'dvorak', 'keypad', 'mac_keypad')
    end

    it 'builds dictionary tries' do
      expect(data.dictionary_tries).to be_a(Hash)
      expect(data.dictionary_tries).not_to be_empty
    end

    it 'creates Trie objects' do
      data.dictionary_tries.each_value do |trie|
        expect(trie).to be_a(Zxcvbn::Trie)
      end
    end

    it 'computes graph statistics' do
      expect(data.graph_stats).to be_a(Hash)
      expect(data.graph_stats).not_to be_empty
    end

    it 'computes stats for all graphs' do
      expect(data.graph_stats.keys).to match_array(data.adjacency_graphs.keys)
    end

    it 'includes average_degree in graph stats' do
      data.graph_stats.each_value do |stats|
        expect(stats).to have_key(:average_degree)
        expect(stats[:average_degree]).to be_a(Float)
        expect(stats[:average_degree]).to be > 0
      end
    end

    it 'includes starting_positions in graph stats' do
      data.graph_stats.each_value do |stats|
        expect(stats).to have_key(:starting_positions)
        expect(stats[:starting_positions]).to be_a(Integer)
        expect(stats[:starting_positions]).to be > 0
      end
    end
  end

  describe 'reading the built-in word lists' do
    it 'refuses a list with a word that is not ASCII' do
      allow_any_instance_of(Pathname).to receive(:binread).and_return("pass\ncaf\xC3\xA9\n".b)
      expect { described_class.new }.to raise_error(RuntimeError, "english_wikipedia.txt holds words that aren't ASCII")
    end

    it "reads them whatever the process's default internal encoding" do
      loaded = with_default_internal(Encoding::UTF_16LE) { described_class.new }
      expect(words_at(loaded.dictionary_tries['passwords'], 'password', 0).last[1]).to be < 100
    end

    def with_default_internal(encoding)
      verbose = $VERBOSE
      original = Encoding.default_internal
      $VERBOSE = nil
      Encoding.default_internal = encoding
      yield
    ensure
      Encoding.default_internal = original
      $VERBOSE = verbose
    end
  end

  describe '#dictionary_tries' do
    it 'ranks the words of a built-in list from 1 in the order they appear' do
      first_word = Zxcvbn::Data.const_get(:DATA_PATH).join('frequency_lists', 'passwords.txt').each_line.first.chomp
      expect(words_at(data.dictionary_tries['passwords'], first_word, 0).last[1]).to eq(1)
    end

    it 'ranks common words lower (more frequent)' do
      rank = words_at(data.dictionary_tries['passwords'], 'password', 0).last[1]
      expect(rank).to be < 100
    end
  end

  describe '#add_word_list' do
    it 'adds a custom dictionary' do
      data.add_word_list('custom', %w[foo bar baz])
      expect(data.ranked_dictionaries).to have_key('custom')
    end

    it 'ranks the custom dictionary' do
      data.add_word_list('custom', %w[foo bar baz])
      dict = data.ranked_dictionaries['custom']
      expect(dict['foo']).to be_a(Integer)
      expect(dict['bar']).to be_a(Integer)
      expect(dict['baz']).to be_a(Integer)
    end

    it 'builds a trie for the custom dictionary' do
      data.add_word_list('custom', %w[foo bar baz])
      expect(data.dictionary_tries).to have_key('custom')
      expect(data.dictionary_tries['custom']).to be_a(Zxcvbn::Trie)
    end

    it 'makes custom words searchable via trie' do
      data.add_word_list('custom', %w[test])
      trie = data.dictionary_tries['custom']
      results = words_at(trie, 'testing', 0)
      expect(results).not_to be_empty
      expect(results.first[0]).to eq('test')
    end

    it 'handles empty word lists' do
      data.add_word_list('empty', [])
      expect(data.ranked_dictionaries['empty']).to be_empty
    end
  end

  describe '#graph_stats' do
    it 'has correct values for qwerty keyboard' do
      stats = data.graph_stats['qwerty']
      expect(stats[:average_degree]).to be_within(0.01).of(4.6)
      expect(stats[:starting_positions]).to eq(94)
    end

    it 'has correct values for keypad' do
      stats = data.graph_stats['keypad']
      expect(stats[:average_degree]).to be_within(0.01).of(5.07)
      expect(stats[:starting_positions]).to eq(15)
    end
  end
end
