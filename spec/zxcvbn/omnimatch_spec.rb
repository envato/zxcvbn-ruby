# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Zxcvbn::Omnimatch do
  let(:data) { ZXCVBN_TEST_DATA }
  let(:omnimatch) { described_class.new(data) }

  describe 'forward matching' do
    def forward_matches(password, user_inputs = [])
      omnimatch.matches(password, user_inputs).reject(&:reversed)
    end

    it 'finds a dictionary word' do
      matches = forward_matches('password')
      expect(matches.any? { |m| m.matched_word == 'password' && m.pattern == 'dictionary' }).to be true
    end

    it 'finds a spatial pattern' do
      matches = forward_matches('qwerty')
      expect(matches.any? { |m| m.pattern == 'spatial' }).to be true
    end

    it 'finds a repeat pattern' do
      matches = forward_matches('aaaa')
      expect(matches.any? { |m| m.pattern == 'repeat' }).to be true
    end

    it 'finds a sequence pattern' do
      matches = forward_matches('abcde')
      expect(matches.any? { |m| m.pattern == 'sequence' }).to be true
    end

    it 'finds a date pattern' do
      matches = forward_matches('12/25/2024')
      expect(matches.any? { |m| m.pattern == 'date' }).to be true
    end

    it 'matches against user-input words' do
      matches = forward_matches('themeforest', ['themeforest'])
      user_match = matches.find { |m| m.dictionary_name == 'user_inputs' }
      expect(user_match).not_to be_nil
      expect(user_match.token).to eq 'themeforest'
    end

    it 'sets correct i/j positions for a dictionary match' do
      matches = forward_matches('xxpasswordxx')
      match = matches.find { |m| m.matched_word == 'password' }
      expect(match.i).to eq 2
      expect(match.j).to eq 9
      expect(match.token).to eq 'password'
    end

    it 'sets correct i/j positions for a spatial match' do
      matches = forward_matches('qwerty')
      match = matches.find { |m| m.pattern == 'spatial' && m.token == 'qwerty' }
      expect(match.i).to eq 0
      expect(match.j).to eq 5
    end
  end

  # reverse_dictionary_matches is private; tested through the public matches interface.
  describe 'reverse dictionary matching' do
    def reversed_matches(password, user_inputs = [])
      omnimatch.matches(password, user_inputs).select(&:reversed)
    end

    it 'finds a built-in dictionary word spelled backwards' do
      matches = reversed_matches('drowssap')
      expect(matches.any? { |m| m.matched_word == 'password' }).to be true
    end

    it 'restores the token to the original (un-reversed) form' do
      match = reversed_matches('drowssap').find { |m| m.matched_word == 'password' }
      expect(match.token).to eq 'drowssap'
    end

    it 'sets the reversed flag' do
      match = reversed_matches('drowssap').find { |m| m.matched_word == 'password' }
      expect(match.reversed).to be true
    end

    it 'flips i/j coordinates back to the original password space' do
      # password = "xxecila" (n=7), user_inputs = ["alice"]
      # reversed  = "alicexx"; "alice" found at i=0, j=4
      # flip: i' = 7-1-4 = 2, j' = 7-1-0 = 6
      # "xxecila"[2..6] == "ecila" ✓
      match = reversed_matches('xxecila', ['alice']).find do |m|
        m.dictionary_name == 'user_inputs'
      end
      expect(match.i).to eq 2
      expect(match.j).to eq 6
    end

    it 'includes user-input words in the reverse pass' do
      matches = reversed_matches('ecila', ['alice'])
      user_match = matches.find { |m| m.dictionary_name == 'user_inputs' }
      expect(user_match).not_to be_nil
      expect(user_match.token).to eq 'ecila'
      expect(user_match.i).to eq 0
      expect(user_match.j).to eq 4
    end
  end

  describe 'word lists added with add_word_list' do
    it 'finds a word the trie cannot hold in a password in the same encoding' do
      data = Zxcvbn::Data.new
      data.add_word_list('cafes', ['café'.encode('ISO-8859-1')])
      password = 'xcafé'.encode('ISO-8859-1')
      found = described_class.new(data).matches(password).select { |m| m.dictionary_name == 'cafes' }
      expect(found.map { |m| [m.i, m.j, m.matched_word] }).to eq([[1, 4, password[1..]]])
    end
  end

  describe 'user inputs' do
    def user_input_matches(password, user_inputs)
      omnimatch.matches(password, user_inputs).select { |m| m.dictionary_name == 'user_inputs' }.map(&:to_h)
    end

    def matched_words(matches)
      matches.map { |m| m.values_at(:matched_word, :reversed, :l33t) }
    end

    describe 'with a trie' do
      {
        'a non-ASCII word' => ['Tr0ub4dour&3 CAFÉ', %w[café troubadour],
                               [['café', nil, nil], ['troubadour', nil, true]]],
        'a reversed word' => ['otavne 3x4mpl3.c0m', %w[envato example.com],
                              [['example.com', nil, true], ['envato', true, nil]]],
        'a user input the trie cannot hold' => ['envato café', ['café'.encode('ISO-8859-1'), 'envato'],
                                                [['envato', nil, nil]]]
      }.each do |example, (password, user_inputs, expected)|
        it "finds the same matches as looking every substring up in the user inputs, for #{example}" do
          allow(Zxcvbn::Trie).to receive(:from_ranked).and_return(nil)
          looked_up = user_input_matches(password, user_inputs)
          expect(Zxcvbn::Trie).to receive(:from_ranked).and_call_original
          with_trie = user_input_matches(password, user_inputs)

          expect(matched_words(with_trie)).to eq expected
          expect(with_trie).to eq looked_up
        end
      end

      it 'leaves out words longer than the password' do
        expect(Zxcvbn::Trie).to receive(:from_ranked).with({ 'envato' => 2 }).and_call_original

        expect(matched_words(user_input_matches('envato!', ['x' * 1000, 'envato']))).to eq [['envato', nil, nil]]
      end

      it "builds the trie when the inputs' characters total the password's length times the longest's (8 * 4 = 32)" do
        expect(Zxcvbn::Trie).to receive(:from_ranked).and_call_original
        user_inputs = ['nvat'] + Array.new(7) { |i| "w#{i}ab" }

        expect(matched_words(user_input_matches('envatoxy', user_inputs))).to eq [['nvat', nil, nil]]
      end
    end

    describe 'without a trie' do
      it 'looks up the substrings of a password the trie cannot search' do
        expect(Zxcvbn::Trie).not_to receive(:from_ranked)
        password = 'xcafé envato'.encode('ISO-8859-1')
        user_inputs = ['café'.encode('ISO-8859-1'), 'envato']

        expect(matched_words(user_input_matches(password, user_inputs)))
          .to eq [['café'.encode('ISO-8859-1'), nil, nil], ['envato', nil, nil]]
      end

      it "looks up the substrings when the inputs' characters total more than the password's length times " \
         "the longest's (36 > 8 * 4)" do
        expect(Zxcvbn::Trie).not_to receive(:from_ranked)
        user_inputs = ['nvat'] + Array.new(8) { |i| "w#{i}ab" }

        expect(matched_words(user_input_matches('envatoxy', user_inputs))).to eq [['nvat', nil, nil]]
      end

      it "looks up the substrings when the inputs' characters total more than the password's length squared " \
         '(66 > 6 * 6)' do
        expect(Zxcvbn::Trie).not_to receive(:from_ranked)
        user_inputs = ['envato'] + Array.new(10) { |i| "word#{i}x" }

        expect(matched_words(user_input_matches('envato', user_inputs))).to eq [['envato', nil, nil]]
      end
    end
  end
end
