# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Zxcvbn::Trie do
  include TrieHelpers

  let(:trie) { described_class.new }

  describe '#initialize' do
    it 'creates an empty trie' do
      expect(trie).to be_a(described_class)
    end
  end

  describe '#insert' do
    it 'inserts a single word with rank' do
      trie.insert('test', 1)
      results = words_at(trie, 'test', 0)

      expect(results).to contain_exactly(['test', 1, 0, 3])
    end

    it 'inserts multiple words' do
      trie.insert('test', 1)
      trie.insert('testing', 2)
      trie.insert('word', 3)

      results = words_at(trie, 'testing', 0)
      expect(results).to contain_exactly(
        ['test', 1, 0, 3],
        ['testing', 2, 0, 6]
      )
    end

    it 'handles words with common prefixes' do
      trie.insert('pass', 1)
      trie.insert('password', 2)
      trie.insert('passwords', 3)

      results = words_at(trie, 'passwords', 0)
      expect(results).to contain_exactly(
        ['pass', 1, 0, 3],
        ['password', 2, 0, 7],
        ['passwords', 3, 0, 8]
      )
    end

    it 'allows updating rank for existing word' do
      trie.insert('test', 1)
      trie.insert('test', 10)

      results = words_at(trie, 'test', 0)
      expect(results).to contain_exactly(['test', 10, 0, 3])
    end

    it 'handles single character words' do
      trie.insert('a', 1)
      trie.insert('i', 2)

      results = words_at(trie, 'a', 0)
      expect(results).to contain_exactly(['a', 1, 0, 0])
    end

    it 'handles empty string insertion gracefully' do
      trie.insert('', 1)
      results = words_at(trie, 'test', 0)

      expect(results).to be_empty
    end
  end

  describe 'finding words' do
    before do
      trie.insert('pass', 1)
      trie.insert('password', 2)
      trie.insert('test', 3)
      trie.insert('testing', 4)
      trie.insert('word', 5)
    end

    it 'finds all matching prefixes from start position' do
      results = words_at(trie, 'password', 0)

      expect(results).to contain_exactly(
        ['pass', 1, 0, 3],
        ['password', 2, 0, 7]
      )
    end

    it 'finds matches from different start positions' do
      results = words_at(trie, 'mypassword', 2)

      expect(results).to contain_exactly(
        ['pass', 1, 2, 5],
        ['password', 2, 2, 9]
      )
    end

    it 'finds nothing when no word matches' do
      results = words_at(trie, 'xyz', 0)

      expect(results).to be_empty
    end

    it 'stops searching when prefix no longer matches' do
      results = words_at(trie, 'passfail', 0)

      expect(results).to contain_exactly(['pass', 1, 0, 3])
    end

    it 'finds nothing past the end of the text' do
      results = words_at(trie, 'test', 10)

      expect(results).to be_empty
    end

    it 'handles start position at text boundary' do
      results = words_at(trie, 'test', 4)

      expect(results).to be_empty
    end

    it 'finds words shortest first' do
      results = words_at(trie, 'testing', 0)

      expect(results[0]).to eq(['test', 3, 0, 3])
      expect(results[1]).to eq(['testing', 4, 0, 6])
    end

    it 'handles partial matches correctly' do
      results = words_at(trie, 'passw', 0)

      expect(results).to contain_exactly(['pass', 1, 0, 3])
    end

    it 'finds multiple separate words in longer text' do
      text = 'testwordpassword'

      results_from_start = words_at(trie, text, 0)
      results_from_word = words_at(trie, text, 4)
      results_from_pass = words_at(trie, text, 8)

      # Only 'test' matches, not 'testing' because text continues with 'word'
      expect(results_from_start).to contain_exactly(['test', 3, 0, 3])
      expect(results_from_word).to contain_exactly(['word', 5, 4, 7])
      expect(results_from_pass).to contain_exactly(
        ['pass', 1, 8, 11],
        ['password', 2, 8, 15]
      )
    end
  end

  describe 'integration with dictionary words' do
    it 'handles common password dictionary words' do
      common_words = {
        'password' => 1,
        '123456' => 2,
        'qwerty' => 3,
        'abc123' => 4,
        'password123' => 5
      }

      common_words.each { |word, rank| trie.insert(word, rank) }

      results = words_at(trie, 'password123', 0)
      expect(results).to contain_exactly(
        ['password', 1, 0, 7],
        ['password123', 5, 0, 10]
      )
    end

    it 'handles name dictionaries' do
      names = {
        'john' => 1,
        'jane' => 2,
        'james' => 3,
        'jennifer' => 4
      }

      names.each { |name, rank| trie.insert(name, rank) }

      results = words_at(trie, 'jamesbond', 0)
      expect(results).to contain_exactly(['james', 3, 0, 4])
    end

    it 'handles case-insensitive matching' do
      trie.insert('password', 1)

      # Trie expects lowercased input (handled by matcher)
      results = words_at(trie, 'password', 0)
      expect(results).to contain_exactly(['password', 1, 0, 7])
    end
  end

  describe 'edge cases' do
    it 'handles very long words' do
      long_word = 'a' * 100
      trie.insert(long_word, 1)

      results = words_at(trie, long_word, 0)
      expect(results).to contain_exactly([long_word, 1, 0, 99])
    end

    it 'handles special characters' do
      trie.insert('test@123', 1)
      trie.insert('hello!world', 2)

      results = words_at(trie, 'test@123', 0)
      expect(results).to contain_exactly(['test@123', 1, 0, 7])
    end

    it 'handles unicode characters' do
      trie.insert('café', 1)
      trie.insert('naïve', 2)

      results = words_at(trie, 'café', 0)
      expect(results).to contain_exactly(['café', 1, 0, 3])
    end

    it 'handles numbers in words' do
      trie.insert('123', 1)
      trie.insert('abc123', 2)
      trie.insert('123abc', 3)

      results = words_at(trie, '123abc', 0)
      expect(results).to contain_exactly(
        ['123', 1, 0, 2],
        ['123abc', 3, 0, 5]
      )
    end
  end

  describe '#each_match' do
    before do
      trie.insert('pass', 1)
      trie.insert('password', 2)
    end

    it 'yields the index of the last character and the rank of each word, shortest first' do
      expect { |b| trie.each_match('xpassword'.codepoints, 1, &b) }.to yield_successive_args([4, 1], [8, 2])
    end

    it 'yields nothing from a position no word begins at' do
      expect { |b| trie.each_match('xpassword'.codepoints, 0, &b) }.not_to yield_control
    end

    it 'finds words with characters beyond the Basic Multilingual Plane' do
      trie.insert('😀x', 3)
      trie.insert('😁x', 4)

      expect(words_at(trie, 'a😁x', 1)).to eq([['😁x', 4, 1, 2]])
    end

    it 'finds the same words as a lookup of every prefix, whatever the codepoints' do
      random = Random.new(2026)
      alphabet = [0x61, 0x62, 0x7F, 0x80, 0xFF, 0xFFFF, 0x10000, 0x10FFFF] +
                 Array.new(8) { random.rand(0x10FFFF) }.reject { |codepoint| codepoint.between?(0xD800, 0xDFFF) }
      random_text = ->(length) { Array.new(length) { alphabet.sample(random:) }.pack('U*') }
      words = Array.new(300) { random_text.call(random.rand(1..4)) }.uniq.each.with_index(1).to_h
      trie = described_class.from_ranked(words)

      200.times do
        # Joining words makes texts that hold long words as well as short ones.
        text = (words.keys.sample(3, random:).join + random_text.call(2))[random.rand(3)..]
        (0...text.length).each do |start|
          expected = (start...text.length).filter_map do |last|
            word = text[start..last]
            [word, words[word], start, last] if words.key?(word)
          end
          expect(words_at(trie, text, start)).to eq(expected)
        end
      end
    end
  end

  describe '#freeze' do
    it 'stops further inserts' do
      trie.insert('pass', 1)
      trie.freeze

      expect { trie.insert('word', 2) }.to raise_error(FrozenError)
      expect { trie.insert('pass', 5) }.to raise_error(FrozenError)
      expect(words_at(trie, 'pass', 0)).to eq([['pass', 1, 0, 3]])
      expect(trie).to be_frozen
    end
  end

  describe '.searchable?' do
    it 'accepts valid UTF-8 text' do
      expect(described_class.searchable?('café')).to be(true)
    end

    it 'accepts ASCII-only text in any ASCII-compatible encoding' do
      expect(described_class.searchable?('cafe'.encode('ISO-8859-1'))).to be(true)
      expect(described_class.searchable?('cafe'.b)).to be(true)
    end

    it 'rejects other text' do
      expect(described_class.searchable?('café'.encode('ISO-8859-1'))).to be(false)
      expect(described_class.searchable?('cafe'.encode('UTF-16LE'))).to be(false)
      expect(described_class.searchable?("caf\xFF".b)).to be(false)
      expect(described_class.searchable?("caf\xFF".dup.force_encoding('UTF-8'))).to be(false)
    end
  end

  describe '#longest_word_length' do
    it 'is the length in characters of the longest word inserted' do
      trie.insert('pass', 1)
      trie.insert('naïveté', 2)
      trie.insert('or', 3)
      expect(trie.longest_word_length).to eq(7)
    end

    it 'is 0 for an empty trie' do
      expect(trie.longest_word_length).to eq(0)
    end
  end

  describe '.ascii_codepoints' do
    let(:non_ascii) { described_class.const_get(:NON_ASCII) }

    it 'keeps the codepoints of ASCII characters and replaces every other character' do
      expect(described_class.ascii_codepoints("caf\xE9!".b)).to eq([99, 97, 102, non_ascii, 33])
      expect(described_class.ascii_codepoints('アa'.encode('Shift_JIS'))).to eq([non_ascii, 97])
      expect(described_class.ascii_codepoints("a\xFFb".dup.force_encoding('UTF-8'))).to eq([97, non_ascii, 98])
    end

    it 'is nil for an encoding that is not ASCII-compatible' do
      expect(described_class.ascii_codepoints('pass'.encode('UTF-16LE'))).to be_nil
    end
  end

  describe '#ascii_only?' do
    it 'is true for an empty trie' do
      expect(trie).to be_ascii_only
    end

    it 'is true while every word inserted is ASCII' do
      trie.insert('pass', 1)
      trie.insert('word', 2)
      expect(trie).to be_ascii_only
    end

    it 'is false once a word with a non-ASCII character is inserted' do
      trie.insert('pass', 1)
      trie.insert('café', 2)
      expect(trie).not_to be_ascii_only
    end
  end

  describe 'searching the ASCII codepoints of text in other encodings' do
    let(:non_ascii) { described_class.const_get(:NON_ASCII) }

    it 'stands in for non-ASCII characters with a codepoint no Unicode character has, that fits an edge key' do
      expect(non_ascii).to be > 0x10FFFF
      expect(non_ascii).to be < 2**described_class.const_get(:CODEPOINT_BITS)
    end

    {
      'Latin-1' => 'aébé'.encode('ISO-8859-1'),
      'Shift_JIS' => 'aアbア'.encode('Shift_JIS'),
      'binary' => "a\xFFb\xFE".b,
      'GB18030' => "a\x81\x30\x81\x30b\x81\x30\x81\x30".dup.force_encoding('GB18030')
    }.each do |name, text|
      it "finds no word at a non-ASCII character in #{name}" do
        ascii = (0..127).map(&:chr)
        ascii.product(ascii).each_with_index { |(a, b), i| trie.insert(a + b, i + 1) }
        ascii.each_with_index { |a, i| trie.insert(a, i + 1) }
        codepoints = described_class.search_codepoints(text)
        non_ascii_indexes = text.each_char.with_index.reject { |char, _| char.ascii_only? }.map(&:last)
        found = (0...text.length).flat_map do |start|
          found_at = []
          trie.each_match(codepoints, start) { |last, _| found_at << (start..last) }
          found_at
        end
        expect(found).to include(0..0)
        expect(found.select { |span| non_ascii_indexes.any? { |index| span.cover?(index) } }).to be_empty
      end
    end
  end

  describe '.search_codepoints' do
    it "is the text's own codepoints when the trie can search it" do
      expect(described_class.search_codepoints('café')).to eq('café'.codepoints)
      expect(described_class.search_codepoints('cafe'.encode('ISO-8859-1'))).to eq('cafe'.codepoints)
    end

    it 'is .ascii_codepoints for text the trie cannot search' do
      text = 'café'.encode('ISO-8859-1')
      expect(described_class.search_codepoints(text)).to eq(described_class.ascii_codepoints(text))
    end

    it 'is nil for an encoding that is not ASCII-compatible' do
      expect(described_class.search_codepoints('café'.encode('UTF-16LE'))).to be_nil
    end
  end

  describe 'text it cannot search' do
    it 'refuses to insert it' do
      expect { trie.insert('café'.encode('ISO-8859-1'), 1) }.to raise_error(ArgumentError)
      expect { trie.insert("caf\xFF".dup.force_encoding('UTF-8'), 1) }.to raise_error(ArgumentError)
    end

    it 'leaves it out when built from a ranked dictionary' do
      trie = described_class.from_ranked({ 'café'.encode('ISO-8859-1') => 1, 'pass' => 2 })
      expect(words_at(trie, 'café', 0)).to be_empty
      expect(words_at(trie, 'pass', 0)).to eq([['pass', 2, 0, 3]])
    end
  end

  describe 'performance characteristics' do
    it 'efficiently handles large dictionaries' do
      # Insert 1000 words
      1000.times do |i|
        trie.insert("word#{i}", i)
      end

      # NOTE: will find all prefix matches (word5, word50, word500)
      results = words_at(trie, 'word500', 0)
      expect(results.last).to eq(['word500', 500, 0, 6])
      expect(results.length).to be > 0
    end

    it 'early terminates on non-matching prefixes' do
      trie.insert('apple', 1)
      trie.insert('application', 2)

      # Should terminate early when 'x' doesn't match
      results = words_at(trie, 'xyz', 0)
      expect(results).to be_empty
    end
  end
end
