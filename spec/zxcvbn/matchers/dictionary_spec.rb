# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Zxcvbn::Matchers::Dictionary do
  describe '#matches' do
    let(:matches) { matcher.matches(password) }
    let(:matched_words) { matches.map(&:matched_word) }

    context 'with Trie-based matching' do
      subject(:matcher) { described_class.new('test', dictionary, trie) }

      let(:dictionary) { { 'password' => 1, 'pass' => 2, 'word' => 3 } }
      let(:trie) do
        trie = Zxcvbn::Trie.new
        dictionary.each { |word, rank| trie.insert(word, rank) }
        trie
      end
      let(:password) { 'password123' }

      it 'finds all matching dictionary words using trie' do
        expect(matched_words).to match_array(%w[pass password word])
      end

      it 'creates matches with correct attributes' do
        pass_match = matches.find { |m| m.matched_word == 'pass' }

        expect(pass_match.i).to eq(0)
        expect(pass_match.j).to eq(3)
        expect(pass_match.token).to eq('pass')
        expect(pass_match.rank).to eq(2)
        expect(pass_match.pattern).to eq('dictionary')
        expect(pass_match.dictionary_name).to eq('test')
      end

      context 'with uppercase letters in the password' do
        let(:password) { 'PassWord123' }

        it 'takes the matched word from the lowercased password and the token from the password' do
          found = matches.map { |m| [m.matched_word, m.token] }
          expect(found).to contain_exactly(%w[pass Pass], %w[password PassWord], %w[word Word])
        end
      end
    end

    context 'with hash-based matching (no trie)' do
      subject(:matcher) { described_class.new('test', dictionary, nil) }

      let(:dictionary) { { 'password' => 1, 'pass' => 2, 'word' => 3 } }
      let(:password) { 'password123' }

      it 'finds all matching dictionary words using hash lookup' do
        expect(matched_words).to match_array(%w[pass password word])
      end

      it 'creates matches with correct attributes' do
        pass_match = matches.find { |m| m.matched_word == 'pass' }

        expect(pass_match.i).to eq(0)
        expect(pass_match.j).to eq(3)
        expect(pass_match.token).to eq('pass')
        expect(pass_match.rank).to eq(2)
        expect(pass_match.pattern).to eq('dictionary')
        expect(pass_match.dictionary_name).to eq('test')
      end
    end

    context 'comparing trie and hash implementations' do
      let(:dictionary) { { 'test' => 1, 'testing' => 2, 'pass' => 3, 'password' => 4 } }
      let(:password) { 'testpassword' }

      let(:trie) do
        trie = Zxcvbn::Trie.new
        dictionary.each { |word, rank| trie.insert(word, rank) }
        trie
      end

      let(:matcher_with_trie) { described_class.new('test', dictionary, trie) }
      let(:matcher_without_trie) { described_class.new('test', dictionary, nil) }

      it 'produces identical results' do
        trie_results = matcher_with_trie.matches(password).map do |m|
          [m.matched_word, m.i, m.j, m.rank]
        end

        hash_results = matcher_without_trie.matches(password).map do |m|
          [m.matched_word, m.i, m.j, m.rank]
        end

        expect(trie_results).to eq(hash_results)
      end
    end

    context 'when downcasing lengthens the password (İ → i + combining dot)' do
      let(:dictionary) { { 'password' => 1, 'pass' => 2, 'word' => 3 } }
      let(:password) { 'İpassword' }

      let(:trie) do
        trie = Zxcvbn::Trie.new
        dictionary.each { |word, rank| trie.insert(word, rank) }
        trie
      end

      let(:trie_matches) { described_class.new('test', dictionary, trie).matches(password) }
      let(:hash_matches) { described_class.new('test', dictionary, nil).matches(password) }

      it 'keeps all match indices within the original password bounds on both paths' do
        (trie_matches + hash_matches).each do |match|
          expect(match.i).to be >= 0
          expect(match.j).to be < password.length
        end
      end

      it 'finds the embedded words with indices aligned to the original password' do
        found = trie_matches.map { |m| [m.matched_word, m.i, m.j] }.sort
        expect(found).to eq([['pass', 1, 4], ['password', 1, 8], ['word', 5, 8]])
      end

      it 'produces identical results from the trie and hash paths' do
        to_tuple = ->(m) { [m.matched_word, m.i, m.j, m.rank] }
        expect(trie_matches.map(&to_tuple)).to eq(hash_matches.map(&to_tuple))
      end
    end

    context 'Given a dictionary of English words' do
      subject(:matcher) do
        described_class.new('Test dictionary', nil, ZXCVBN_TEST_DATA.dictionary_tries['english_wikipedia'])
      end

      let(:password) { 'whatisinit' }

      it 'finds all the matches' do
        expect(matched_words).to match_array %w[at in is]
      end
    end

    context 'Given a custom dictionary' do
      subject(:matcher) { described_class.new('Test dictionary', dictionary) }

      let(:dictionary) { Zxcvbn::DictionaryRanker.rank_dictionary(%w[test AB10CD]) }
      let(:password) { 'AB10CD' }

      it 'matches uppercase passwords with normalised dictionary entries' do
        expect(matched_words).to match_array(%w[ab10cd])
      end
    end
  end

  context 'with text in several encodings' do
    let(:words) { ['café', '荁', 'pass', 'café'.encode('ISO-8859-1'), 'ア'.encode('Shift_JIS')] }
    let(:dictionary) { Zxcvbn::DictionaryRanker.rank_dictionary(words) }
    let(:with_trie) { described_class.new('test', dictionary, Zxcvbn::Trie.from_ranked(dictionary)) }
    let(:without_trie) { described_class.new('test', dictionary) }
    let(:to_tuple) { ->(m) { [m.matched_word, m.token, m.i, m.j, m.rank] } }

    {
      'UTF-8' => 'xcafé 荁pass',
      'ASCII-only Latin-1' => 'xpass'.encode('ISO-8859-1'),
      'ASCII-only US-ASCII' => 'xpass'.encode('US-ASCII'),
      'ASCII-only Shift_JIS' => 'xpass'.encode('Shift_JIS'),
      'Latin-1' => 'xcafé pass'.encode('ISO-8859-1'),
      'Shift_JIS' => 'アpass'.encode('Shift_JIS'),
      'an emoji that is two characters in UTF-8' => "\xF2\xD9pass".b.force_encoding('SJIS-SoftBank'),
      'binary' => "pass\xFF\xFEcaf\xE9".b,
      'UTF-16' => 'café pass'.encode('UTF-16LE')
    }.each do |name, password|
      it "finds the same matches with and without a trie in #{name}" do
        expect(with_trie.matches(password).map(&to_tuple)).to eq(without_trie.matches(password).map(&to_tuple))
      end

      it "finds the same matches at each position with and without a trie in #{name}" do
        lowercased = Zxcvbn::CaseHelpers.downcase_preserving_length(password)
        (0...password.length).each do |start|
          expect(with_trie.lowercase_matches_at(lowercased, start).map(&to_tuple))
            .to eq(without_trie.lowercase_matches_at(lowercased, start).map(&to_tuple))
        end
      end
    end

    it 'matches a word in the same encoding as the password' do
      password = 'xcafé'.encode('ISO-8859-1')
      expect(with_trie.matches(password).map(&to_tuple)).to eq([[password[1..], password[1..], 1, 4, 4]])
    end

    it 'matches a word by its characters, not by a codepoint shared across encodings' do
      # ア is 0x8341 in Shift_JIS, the Unicode codepoint of 荁.
      password = 'ア'.encode('Shift_JIS')
      expect(with_trie.matches(password).map(&to_tuple)).to eq([[password, password, 0, 0, 5]])
    end

    it 'finds no word through a codepoint wider than an edge key' do
      # U+0080 in GB18030, whose codepoint there is 0x81308130: wider than a trie's edge key holds.
      wide = "\x81\x30\x81\x30".dup.force_encoding('GB18030')
      dictionary = { 'a'.encode('GB18030') + wide => 1 }
      matcher = described_class.new('test', dictionary, Zxcvbn::Trie.from_ranked(dictionary))
      expect(matcher.matches(wide)).to eq([])
    end

    it 'keeps match positions within an emoji password that is longer in UTF-8' do
      password = "\xF2\xD9pass".b.force_encoding('SJIS-SoftBank')
      expect(with_trie.matches(password).map { |m| [m.i, m.j] }).to eq([[1, 4]])
    end
  end

  context 'with only a trie of ASCII words' do
    let(:dictionary) { Zxcvbn::DictionaryRanker.rank_dictionary(%w[pass word password caf]) }
    let(:trie_only) { described_class.new('test', nil, Zxcvbn::Trie.from_ranked(dictionary)) }
    let(:hash_only) { described_class.new('test', dictionary) }
    let(:to_tuple) { ->(m) { [m.matched_word, m.token, m.i, m.j, m.rank] } }

    {
      'UTF-8' => 'xcafé password',
      'Latin-1' => 'xcafé password'.encode('ISO-8859-1'),
      'Shift_JIS' => 'アpassword'.encode('Shift_JIS'),
      'binary' => "pass\xFF\xFEcaf\xE9".b,
      'GB18030, with a codepoint wider than an edge key' => "\x81\x30\x81\x30pass".dup.force_encoding('GB18030'),
      'UTF-16' => 'café pass'.encode('UTF-16LE')
    }.each do |name, password|
      it "finds what the ranked dictionary finds in #{name}" do
        expect(trie_only.matches(password).map(&to_tuple)).to eq(hash_only.matches(password).map(&to_tuple))
      end

      it "finds what the ranked dictionary finds at each position in #{name}" do
        lowercased = Zxcvbn::CaseHelpers.downcase_preserving_length(password)
        (0...password.length).each do |start|
          expect(trie_only.lowercase_matches_at(lowercased, start).map(&to_tuple))
            .to eq(hash_only.lowercase_matches_at(lowercased, start).map(&to_tuple))
        end
      end
    end

    it 'takes its longest word length from the trie' do
      expect(trie_only.longest_word_length).to eq(8)
    end
  end

  describe '#lowercase_matches_at' do
    let(:dictionary) { { 'pass' => 2, 'password' => 1, 'word' => 3, 'or' => 4 } }
    let(:trie) { Zxcvbn::Trie.from_ranked(dictionary) }
    let(:password) { 'xpassword' }

    shared_examples 'matching from one position' do
      it 'returns only the matches that begin at the position, shortest first' do
        found = matcher.lowercase_matches_at(password, 1).map { |m| [m.matched_word, m.token, m.i, m.j, m.rank] }
        expect(found).to eq([['pass', 'pass', 1, 4, 2], ['password', 'password', 1, 8, 1]])
      end

      it 'returns no matches from a position no word begins at' do
        expect(matcher.lowercase_matches_at(password, 0)).to be_empty
      end

      it 'together over every position, returns what #matches returns' do
        all = (0...password.length).flat_map { |start| matcher.lowercase_matches_at(password, start) }
        expect(all.map(&:to_h)).to eq(matcher.matches(password).map(&:to_h))
      end

      it "returns the same matches when given the password's codepoints" do
        codepoints = password.codepoints
        (0...password.length).each do |start|
          expect(matcher.lowercase_matches_at(password, start, codepoints).map(&:to_h))
            .to eq(matcher.lowercase_matches_at(password, start).map(&:to_h))
        end
      end
    end

    context 'with a trie' do
      subject(:matcher) { described_class.new('test', dictionary, trie) }

      it_behaves_like 'matching from one position'
    end

    context 'without a trie' do
      subject(:matcher) { described_class.new('test', dictionary) }

      it_behaves_like 'matching from one position'
    end
  end

  describe '#longest_word_length' do
    it "is the length of the dictionary's longest word" do
      expect(described_class.new('test', { 'pass' => 1, 'password' => 2, 'or' => 3 }).longest_word_length).to eq(8)
    end

    it 'is 0 for an empty dictionary' do
      expect(described_class.new('test', {}).longest_word_length).to eq(0)
    end
  end

  describe '#initialize' do
    it 'takes a trie of only ASCII words without a ranked dictionary' do
      expect { described_class.new('test', nil, Zxcvbn::Trie.from_ranked({ 'pass' => 1 })) }.not_to raise_error
    end

    it 'refuses no ranked dictionary and no trie' do
      expect { described_class.new('test', nil) }.to raise_error(ArgumentError)
    end

    it 'refuses a trie with a non-ASCII word without a ranked dictionary' do
      expect { described_class.new('test', nil, Zxcvbn::Trie.from_ranked({ 'café' => 1 })) }
        .to raise_error(ArgumentError)
    end
  end
end
