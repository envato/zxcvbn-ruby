# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Zxcvbn::Scorer do
  subject(:scorer) { described_class.new(ZXCVBN_TEST_DATA, Zxcvbn::Omnimatch.new(ZXCVBN_TEST_DATA), Time.now.year) }

  describe '#most_guessable_match_sequence' do
    context 'with an empty password' do
      it 'returns guesses of 1 and an empty sequence' do
        result = scorer.most_guessable_match_sequence('', [])
        expect(result.guesses).to eq 1
        expect(result.sequence).to be_empty
      end
    end

    context 'with no matches (bruteforce only)' do
      it 'returns a single bruteforce match spanning the whole password' do
        result = scorer.most_guessable_match_sequence('abc', [])
        expect(result.guesses).to eq 1001
        expect(result.sequence.count).to eq 1
        expect(result.sequence.first.pattern).to eq 'bruteforce'
        expect(result.sequence.first.token).to eq 'abc'
      end
    end

    context 'when a match covers the full password' do
      it 'prefers a cheap match over bruteforce' do
        match = Zxcvbn::MatchBuilder.new(pattern: 'dictionary', i: 0, j: 2, token: 'abc', rank: 1)
        result = scorer.most_guessable_match_sequence('abc', [match])
        expect(result.sequence.length).to eq 1
        expect(result.sequence.first).to be_a(Zxcvbn::Match)
        expect(result.sequence.first).to be_frozen
        expect(result.sequence.first).to have_attributes(pattern: 'dictionary', i: 0, j: 2, token: 'abc')
        expect(result.guesses).to be < 1001 # cheaper than bruteforce of 'abc' (10^3 + 1)
      end

      it 'prefers bruteforce when the match exceeds its cost' do
        # rank=2000 → match guesses=2001; bruteforce of 'abc' = 1001
        match = Zxcvbn::MatchBuilder.new(pattern: 'dictionary', i: 0, j: 2, token: 'abc', rank: 2000)
        result = scorer.most_guessable_match_sequence('abc', [match])
        expect(result.sequence.length).to eq 1
        expect(result.sequence.first.pattern).to eq 'bruteforce'
      end
    end

    context 'with two adjacent matches covering the full password' do
      let(:match1) { Zxcvbn::MatchBuilder.new(pattern: 'dictionary', i: 0, j: 3, token: 'abcd', rank: 1) }
      let(:match2) { Zxcvbn::MatchBuilder.new(pattern: 'dictionary', i: 4, j: 7, token: 'efgh', rank: 1) }

      it 'chains the matches and applies the sequence-length penalty' do
        result = scorer.most_guessable_match_sequence('abcdefgh', [match1, match2])
        expect(result.guesses).to eq 15_000
        expect(result.sequence.length).to eq 2
        expect(result.sequence[0]).to have_attributes(pattern: 'dictionary', i: 0, j: 3, token: 'abcd')
        expect(result.sequence[1]).to have_attributes(pattern: 'dictionary', i: 4, j: 7, token: 'efgh')
      end

      it 'omits the sequence-length penalty when exclude_additive is true' do
        result = scorer.most_guessable_match_sequence('abcdefgh', [match1, match2], exclude_additive: true)
        expect(result.guesses).to eq 5_000
        expect(result.sequence.length).to eq 2
        expect(result.sequence[0]).to have_attributes(pattern: 'dictionary', i: 0, j: 3, token: 'abcd')
        expect(result.sequence[1]).to have_attributes(pattern: 'dictionary', i: 4, j: 7, token: 'efgh')
      end
    end

    context 'with three non-overlapping matches covering the full password' do
      # 4-char subtokens on a 12-char password: bruteforce of any 8-char prefix (10^8)
      # is far more expensive than the 3-match path, so the DP picks the 3 matches.
      let(:match_a) { Zxcvbn::MatchBuilder.new(pattern: 'dictionary', i: 0, j: 3, token: 'abcd', rank: 1) }
      let(:match_b) { Zxcvbn::MatchBuilder.new(pattern: 'dictionary', i: 4, j: 7, token: 'efgh', rank: 1) }
      let(:match_c) { Zxcvbn::MatchBuilder.new(pattern: 'dictionary', i: 8, j: 11, token: 'ijkl', rank: 1) }

      it 'chains all three and applies the sequence-length penalty' do
        # Each subtoken min_guesses=50; l=3: 3! × 50³ + 10000² = 750_000 + 100_000_000
        result = scorer.most_guessable_match_sequence('abcdefghijkl', [match_a, match_b, match_c])
        expect(result.sequence.length).to eq 3
        expect(result.sequence[0]).to have_attributes(pattern: 'dictionary', i: 0, j: 3, token: 'abcd')
        expect(result.sequence[1]).to have_attributes(pattern: 'dictionary', i: 4, j: 7, token: 'efgh')
        expect(result.sequence[2]).to have_attributes(pattern: 'dictionary', i: 8, j: 11, token: 'ijkl')
        expect(result.guesses).to eq 100_750_000
      end
    end

    context 'with a partial match leaving a gap' do
      it 'fills the uncovered region with bruteforce' do
        # match covers 'abcd'; DP must cover 'efgh' with bruteforce
        match = Zxcvbn::MatchBuilder.new(pattern: 'dictionary', i: 0, j: 3, token: 'abcd', rank: 1)
        result = scorer.most_guessable_match_sequence('abcdefgh', [match])
        expect(result.sequence.length).to eq 2
        expect(result.sequence.first).to have_attributes(pattern: 'dictionary', i: 0, j: 3, token: 'abcd')
        expect(result.sequence.last.pattern).to eq 'bruteforce'
        expect(result.sequence.last.token).to eq 'efgh'
      end
    end

    context 'dominance pruning — two candidates at the same j and l' do
      it 'keeps the cheaper match when a more expensive one arrives later' do
        cheap = Zxcvbn::MatchBuilder.new(pattern: 'dictionary', i: 0, j: 3, token: 'abcd', rank: 1)
        expensive = Zxcvbn::MatchBuilder.new(pattern: 'dictionary', i: 0, j: 3, token: 'abcd', rank: 500)
        result = scorer.most_guessable_match_sequence('abcd', [cheap, expensive])
        expect(result.sequence.length).to eq 1
        expect(result.sequence.first).to have_attributes(rank: 1)
        expect(result.guesses).to be < 500
      end

      it 'picks a length-1 sequence over a more expensive length-2 sequence at the same j' do
        # single match covers full password cheaply
        single = Zxcvbn::MatchBuilder.new(pattern: 'dictionary', i: 0, j: 5, token: 'abcdef', rank: 1)
        # two-match path ending at j=5: first covers 'abc', second 'def', both rank=1 → more expensive
        left  = Zxcvbn::MatchBuilder.new(pattern: 'dictionary', i: 0, j: 2, token: 'abc', rank: 1)
        right = Zxcvbn::MatchBuilder.new(pattern: 'dictionary', i: 3, j: 5, token: 'def', rank: 1)
        result = scorer.most_guessable_match_sequence('abcdef', [single, left, right])
        expect(result.sequence.length).to eq 1
        expect(result.sequence.first).to have_attributes(pattern: 'dictionary', i: 0, j: 5)
      end
    end

    context 'dominance pruning — candidates at different lengths' do
      def match(first, last, guesses)
        Zxcvbn::MatchBuilder.new(pattern: 'dictionary', i: first, j: last, token: 'x' * (last - first + 1), guesses:)
      end

      def summary(result)
        result.sequence.map { |m| [m.pattern, m.i, m.j] }
      end

      it 'records a candidate whose total overflows to infinity when nothing has reached its end yet' do
        matches = [match(0, 3, 11), match(9, 10, 1e300), match(11, 14, 10), match(4, 6, 50)]
        result = scorer.most_guessable_match_sequence('x' * 22, matches)
        expect(result.guesses).to eq 2.64001e+17
        expect(summary(result)).to eq [
          ['dictionary', 0, 3], ['bruteforce', 4, 10], ['dictionary', 11, 14], ['bruteforce', 15, 21]
        ]
      end

      it 'rejects a longer sequence whose total equals that of a shorter one' do
        matches = [match(0, 0, 5), match(2, 2, 1_000_000)]
        result = scorer.most_guessable_match_sequence('x' * 3, matches, exclude_additive: true)
        expect(result.guesses).to eq 1000.0
        expect(summary(result)).to eq [['bruteforce', 0, 2]]
      end

      it 'compares a candidate longer than any sequence recorded so far against the lowest total' do
        matches = [match(0, 1, 50), match(6, 7, 1000), match(7, 8, 1e300), match(1, 1, 1)]
        result = scorer.most_guessable_match_sequence('x' * 9, matches)
        expect(result.guesses).to eq 1_000_000_001.0
        expect(summary(result)).to eq [['bruteforce', 0, 8]]
      end
    end
  end

  describe '#repeat_guesses' do
    it 'uses the scorer reference_year when scoring the base token' do
      scorer = described_class.new(ZXCVBN_TEST_DATA, Zxcvbn::Omnimatch.new(ZXCVBN_TEST_DATA), 1990)
      match = Zxcvbn::MatchBuilder.new(
        pattern: 'repeat', token: '19851985', i: 0, j: 7,
        base_token: '1985', repeat_count: 2
      )
      # '1985' scores as a year: year_space = max(|1985-1990|, 20) = 20; DP total = 21
      # repeat_guesses = base_guesses * repeat_count = 21 * 2 = 42
      expect(scorer.repeat_guesses(match)).to eq 42
    end
  end
end
