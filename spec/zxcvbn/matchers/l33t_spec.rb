# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Zxcvbn::Matchers::L33t do
  let(:matcher) { described_class.new([dictionary_matcher]) }
  # Custom dictionary with words needed for l33t substitution tests.
  # Using a fixed set rather than the real english list avoids test brittleness
  # when frequency list data changes.
  let(:dictionary) { Zxcvbn::DictionaryRanker.rank_dictionary(%w[pas a as ass hello word testing]) }
  let(:dictionary_matcher) { Zxcvbn::Matchers::Dictionary.new('english_wikipedia', dictionary) }

  describe '#relevant_l33t_substitutions' do
    it 'returns relevant l33t substitutions' do
      expect(matcher.relevent_l33t_subtable('p@ssw1rd24')).to eq(
        { 'a' => ['4', '@'], 'i' => ['1'], 'l' => ['1'], 'z' => ['2'] }
      )
    end
  end

  describe 'possible l33t substitutions' do
    context 'with 2 possible substitutions' do
      it 'returns the correct possible substitutions' do
        substitutions = { 'a' => ['@'], 'i' => ['1'] }
        expect(matcher.l33t_subs(substitutions)).to match_array([{ '@' => 'a', '1' => 'i' }])
      end

      it 'returns the correct possible substitutions with multiple options' do
        substitutions = { 'a' => ['@', '4'], 'i' => ['1'] }
        expect(matcher.l33t_subs(substitutions)).to match_array(
          [
            { '@' => 'a', '1' => 'i' },
            { '4' => 'a', '1' => 'i' }
          ]
        )
      end
    end

    context 'with 3 possible substitutions' do
      it 'returns the correct possible substitutions' do
        substitutions = { 'a' => ['@'], 'i' => ['1'], 'z' => ['3'] }
        expect(matcher.l33t_subs(substitutions)).to match_array([{ '@' => 'a', '1' => 'i', '3' => 'z' }])
      end
    end

    context 'with 4 possible substitutions' do
      it 'returns the correct possible substitutions' do
        substitutions = { 'a' => ['@'], 'i' => ['1'], 'z' => ['3'], 'b' => ['8'] }
        expect(matcher.l33t_subs(substitutions)).to match_array([{ '@' => 'a', '1' => 'i', '3' => 'z', '8' => 'b' }])
      end
    end
  end

  describe '#matches' do
    subject(:matches) { matcher.matches('p@ssword') }

    it "doesn't find 'password' because it's not in the dictionary" do
      expect(matches.map(&:matched_word)).not_to include 'password'
    end

    it 'finds the correct matches' do
      expect(matches.map(&:matched_word)).to match_array(%w[pas a as ass])
    end

    it 'sets the token correctly on those matches' do
      expect(matches.map(&:token)).to match_array(%w[p@s @ @s @ss])
    end

    it 'sets the substituions used' do
      expect(matches.map(&:sub)).to match_array(
        [
          { '@' => 'a' },
          { '@' => 'a' },
          { '@' => 'a' },
          { '@' => 'a' }
        ]
      )
    end

    it 'marks all matches as l33t' do
      expect(matches.map(&:l33t).uniq).to eq([true])
    end

    it 'sets the sub_display field' do
      expect(matches.first.sub_display).to eq('@ -> a')
    end

    context 'with no l33t characters' do
      it 'returns empty array for password without l33t chars' do
        expect(matcher.matches('password')).to be_empty
      end

      it 'returns empty array for simple words' do
        expect(matcher.matches('hello')).to be_empty
      end
    end

    context 'with multiple l33t substitutions' do
      it 'handles multiple substitution types' do
        matches = matcher.matches('p@ssw0rd')
        expect(matches).not_to be_empty
        expect(matches.any? { |m| m.sub.keys.include?('@') }).to be true
        expect(matches.any? { |m| m.sub.keys.include?('0') }).to be true
      end

      it 'creates correct sub_display for multiple substitutions' do
        matches = matcher.matches('h3ll0')
        multi_sub_match = matches.find { |m| m.sub.length > 1 }
        expect(multi_sub_match.sub_display).to include('->')
      end
    end

    context 'with same character representing different letters' do
      it 'handles ambiguous l33t characters' do
        # '1' can represent both 'i' and 'l'
        matches = matcher.matches('test1ng')
        expect(matches).not_to be_empty
      end
    end

    context 'with uppercase l33t speak' do
      it 'finds matches in mixed case passwords' do
        matches = matcher.matches('P@ssW0RD')
        expect(matches).not_to be_empty
      end

      it 'preserves original case in token' do
        matches = matcher.matches('P@SS')
        uppercase_match = matches.find { |m| m.token == 'P@S' }
        expect(uppercase_match).not_to be_nil
        expect(uppercase_match.token).to eq('P@S')
        expect(uppercase_match.matched_word).to eq('pas')
      end
    end

    context 'when several substitution combinations find the same word at the same position' do
      # '1' stands for 'i' in one combination and 'l' in another; both turn '@' into 'a'.
      it 'returns the match once' do
        found = matcher.matches('@1').map { |m| [m.i, m.j, m.matched_word] }
        expect(found).to eq([[0, 0, 'a']])
      end
    end

    describe 'compared with searching every combination in full' do
      # Applies each combination to the whole password and searches all of it.
      # Of matches that share a position, word and dictionary, keeps the first.
      def every_combination_matches(matcher, dictionary_matchers, password)
        lowercased = password.downcase
        subs = matcher.l33t_subs(matcher.relevent_l33t_subtable(lowercased))
        all = subs.flat_map do |sub|
          subbed = matcher.translate(lowercased, sub)
          dictionary_matchers.flat_map do |dictionary_matcher|
            dictionary_matcher.matches(subbed).filter_map do |m|
              token = password[m.i..m.j]
              next if token.downcase == m.matched_word

              [m.dictionary_name, m.i, m.j, m.matched_word, token, sub.select { |s, _| token.include?(s) }.to_a]
            end
          end
        end
        all.uniq { |dictionary_name, i, j, word| [dictionary_name, i, j, word] }
      end

      def found(matches)
        matches.map { |m| [m.dictionary_name, m.i, m.j, m.matched_word, m.token, m.sub.to_a] }
      end

      context 'with a small dictionary' do
        let(:dictionary) { Zxcvbn::DictionaryRanker.rank_dictionary(%w[pas a as ass il li lit tilt it till sit]) }

        ['7i|7', '+1|7', '$1|7+1|7', '|1|7', 'p@$$w0rd1!|7+3', '$!7$1+'].each do |password|
          it "returns the same matches in the same order for #{password.inspect}" do
            expect(found(matcher.matches(password)))
              .to eq(every_combination_matches(matcher, [dictionary_matcher], password))
          end
        end
      end

      context 'with the built-in dictionaries' do
        let(:dictionary_matchers) do
          ZXCVBN_TEST_DATA.dictionary_tries.map do |name, trie|
            Zxcvbn::Matchers::Dictionary.new(name, nil, trie)
          end
        end
        let(:matcher) { described_class.new(dictionary_matchers) }

        [
          'p@$$w0rd1!|7+3', 'Tr0ub4dour&3', '$70ry+e1|!n9',
          'gT7$kP2!xQ9@mZ4#vL8%nB3^wR6&yH1*cJ5(dF0)sA7_eU2+iO9-pK4'
        ].each do |password|
          it "returns the same matches in the same order for #{password.inspect}" do
            expect(found(matcher.matches(password)))
              .to eq(every_combination_matches(matcher, dictionary_matchers, password))
          end
        end

        context 'in passwords the tries cannot search' do
          let(:ranked_matchers) do
            ZXCVBN_TEST_DATA.dictionary_tries.keys.map do |name|
              words = Zxcvbn::Data.const_get(:DATA_PATH).join('frequency_lists', "#{name}.txt").read.split
              Zxcvbn::Matchers::Dictionary.new(name, Zxcvbn::DictionaryRanker.rank_dictionary(words))
            end
          end

          {
            'Latin-1' => 'p@$$w0rdé1!|7+3'.encode('ISO-8859-1'),
            'binary' => "p@$$w0rd\xFF1!|7+3".b,
            'Shift_JIS' => 'アTr0ub4dour&3'.encode('Shift_JIS')
          }.each do |name, password|
            it "finds what the ranked word lists find in #{name}" do
              expect(found(matcher.matches(password)))
                .to eq(found(described_class.new(ranked_matchers).matches(password)))
            end
          end
        end
      end
    end

    context 'with words outside ASCII' do
      let(:dictionary) { Zxcvbn::DictionaryRanker.rank_dictionary(%w[café]) }

      shared_examples 'matching by character' do
        it 'finds the word with a substitution' do
          expect(matcher.matches('c@fé').map { |m| [m.matched_word, m.token, m.sub] })
            .to eq([['café', 'c@fé', { '@' => 'a' }]])
        end

        it 'finds nothing where the word has no substitution in it' do
          expect(matcher.matches('café!')).to be_empty
        end

        it 'finds nothing in a password whose characters are in another encoding' do
          expect(matcher.matches('c@fé'.encode('ISO-8859-1'))).to be_empty
        end
      end

      context 'with a trie' do
        let(:dictionary_matcher) do
          Zxcvbn::Matchers::Dictionary.new('english_wikipedia', dictionary, Zxcvbn::Trie.from_ranked(dictionary))
        end

        it_behaves_like 'matching by character'
      end

      context 'without a trie' do
        it_behaves_like 'matching by character'
      end
    end

    context 'with edge cases' do
      it 'handles empty password' do
        expect(matcher.matches('')).to be_empty
      end

      it 'handles password with only l33t characters' do
        matches = matcher.matches('@$')
        expect(matches).to be_an(Array)
      end

      it 'handles repeated l33t characters' do
        matches = matcher.matches('@@@@')
        expect(matches).to be_an(Array)
      end
    end
  end

  describe '#translate' do
    it 'substitutes l33t characters with their letter equivalents' do
      substitution = { '@' => 'a', '0' => 'o' }
      expect(matcher.translate('p@ssw0rd', substitution)).to eq('password')
    end

    it 'leaves non-substituted characters unchanged' do
      substitution = { '@' => 'a' }
      expect(matcher.translate('p@ssword', substitution)).to eq('password')
    end

    it 'handles empty password' do
      expect(matcher.translate('', { '@' => 'a' })).to eq('')
    end

    it 'handles empty substitution table' do
      expect(matcher.translate('password', {})).to eq('password')
    end

    it 'handles multiple occurrences of same character' do
      substitution = { '@' => 'a' }
      expect(matcher.translate('@@@@', substitution)).to eq('aaaa')
    end

    it 'only substitutes specified characters' do
      substitution = { '3' => 'e' }
      expect(matcher.translate('l33t', substitution)).to eq('leet')
    end

    it 'treats characters with a meaning in String#tr as themselves' do
      substitution = { '^' => 'a', '-' => 'b', '\\' => 'c' }
      expect(matcher.translate('x^y-z\\w', substitution)).to eq('xaybzcw')
    end
  end
end
