# frozen_string_literal: true

require 'zxcvbn/guesses'
require 'zxcvbn/crack_time'
require 'zxcvbn/score'
require 'zxcvbn/match_builder'

module Zxcvbn
  # Finds the match sequence that minimises the total number of guesses
  # required to crack a password, using dynamic programming.
  # @api private
  class Scorer
    include Guesses
    include CrackTime

    # Hash{Integer => Float} — factorial lookup for the DP hot loop.
    # Keys must be non-negative integers. Precomputed to 170 (the last value
    # before overflow); returns Float::MAX for any key > 170.
    FACTORIAL = (0..170).each_with_object(Hash.new { Float::MAX }) do |n, h|
      h[n] = n < 2 ? 1.0 : h[n - 1] * n
    end.freeze

    # Hash{Integer => Float} — powers of {MIN_GUESSES_BEFORE_GROWING_SEQUENCE} for
    # the additive sequence-length penalty. Keys must be non-negative integers.
    # Precomputed to 77 (the last value before overflow); returns Float::MAX for
    # any key > 77.
    MIN_GUESSES_POW = (0..77).each_with_object(Hash.new { Float::MAX }) do |n, h|
      h[n] = MIN_GUESSES_BEFORE_GROWING_SEQUENCE.to_f**n
    end.freeze

    # Marks a sequence length with no total recorded yet. NaN compares false with every
    # number, so a candidate is never rejected because of it.
    NO_ENTRY = Float::NAN

    private_constant :FACTORIAL, :MIN_GUESSES_POW, :NO_ENTRY

    # @param data [Data] the loaded frequency list and graph data
    # @param omnimatch [Omnimatch] shared omnimatch instance
    # @param reference_year [Integer] year used for date/year guess calculations
    def initialize(data, omnimatch, reference_year)
      @data = data
      @omnimatch = omnimatch
      @reference_year = reference_year
      @repeat_cache = {}
    end

    attr_reader :data

    # Find the match sequence that minimises total guesses for a password.
    #
    # Uses a DP over positions in the password. At each position k and sequence
    # length l, the total cost is:
    #   factorial(l) * product_of_guesses + MIN_GUESSES^(l-1)
    #
    # The additive penalty discourages padding attacks where an adversary
    # splits a password into many low-guesses submatches.
    #
    # @param password [String] the password to analyse
    # @param matches [Array<MatchBuilder>] candidate matches from the matchers
    # @param exclude_additive [Boolean] omit the sequence-length penalty
    #   (used when recursively analysing repeat base tokens)
    # @return [Score] the optimal score with match sequence and guess count
    def most_guessable_match_sequence(password, matches, exclude_additive: false)
      n = password.length

      return build_score(password, [], 1.0) if n.zero?

      # Index matches by their last character (j). matches_by_j is sized to the
      # password, so this relies on every match satisfying 0 <= m.j < n (and
      # 0 <= m.i <= m.j) — match indices must be positions in `password`.
      # Matchers uphold this by matching against a lowercased view that keeps the
      # original character length; see CaseHelpers.downcase_preserving_length. A
      # match with j >= n reads a nil slot below and raises NoMethodError, so any
      # new matcher must preserve this invariant.
      matches_by_j = Array.new(n) { [] }
      matches.each { |m| matches_by_j[m.j] << m }
      matches_by_j.each { |arr| arr.sort_by!(&:i) }

      # m[k][l]           = best match for a sequence of l matches ending at position k
      # pi_float[k][l]    = cumulative guess product for those l matches as Float (avoids Bignum
      #                     integer multiplication; each step is Integer × Float → Float)
      # g[k][l]           = total guesses (FACTORIAL[l] * pi_float + penalty) as Float
      # g_log10[k][l]     = log10(g[k][l])
      # best_log10[k][l]  = lowest g_log10[k][u] for any u <= l, or NO_ENTRY if there is none yet;
      #                     lengths past the end of the array share its last value
      m          = Array.new(n) { {} }
      pi_float   = Array.new(n) { {} }
      g          = Array.new(n) { {} }
      g_log10    = Array.new(n) { {} }
      best_log10 = Array.new(n) { [NO_ENTRY] }

      # Considers a sequence of l matches whose last match spans i..j and needs est guesses.
      # Records its totals unless a sequence of at most l matches ending at j already costs no
      # more. Returns whether it recorded them; the caller then stores the match in m[j][l].
      update = lambda do |i, j, l, est|
        pi_prev = l > 1 ? pi_float[i - 1][l - 1] : 1.0
        candidate = FACTORIAL[l] * est * pi_prev
        candidate += MIN_GUESSES_POW[l - 1] unless exclude_additive
        candidate_log10 = ::Math.log10(candidate)
        best = best_log10[j]
        return false if (best[l] || best.last) <= candidate_log10

        g[j][l]        = candidate
        g_log10[j][l]  = candidate_log10
        pi_float[j][l] = est * pi_prev
        # Lower the lowest totals for length l and above to this candidate's, stopping at the first
        # length whose total is already no higher. NO_ENTRY lengths come first and recorded totals
        # never rise with length, so the lengths to lower run consecutively from l.
        best.fill(best.last, best.length..l)
        lowered_until = (l...best.length).find { |u| best[u] <= candidate_log10 } || best.length
        best.fill(candidate_log10, l...lowered_until)
        true
      end

      # Guesses#estimate_guesses bases a bruteforce match's guesses on its length alone, so each
      # length is estimated once.
      bruteforce_guesses_by_length = Hash.new do |cache, length|
        cache[length] = estimate_guesses(bruteforce_match(0, length - 1, password), password)
      end

      (0...n).each do |k|
        matches_by_j[k].each do |match|
          est = estimate_guesses(match, password)
          previous_lengths = match.i.positive? ? m[match.i - 1].keys : [0]
          previous_lengths.each { |l| m[k][l + 1] = match if update.call(match.i, k, l + 1, est) }
        end

        # Try bruteforce segments ending at k. Most of these candidates lose, so the loop rejects
        # them with its own copy of update's cost calculation and check, without calling update.
        # Keep the two copies identical: if the copy is stricter, the loop drops candidates that
        # update would keep.
        m[k][1] = bruteforce_match(0, k, password) if update.call(0, k, 1, bruteforce_guesses_by_length[k + 1])
        best = best_log10[k]
        (1..k).each do |t|
          est = bruteforce_guesses_by_length[k - t + 1]
          prev_pi = pi_float[t - 1]
          bf = nil
          m[t - 1].each do |l, prev_match|
            next if prev_match.pattern == 'bruteforce'

            candidate = FACTORIAL[l + 1] * est * prev_pi[l]
            candidate += MIN_GUESSES_POW[l] unless exclude_additive
            next if (best[l + 1] || best.last) <= ::Math.log10(candidate)

            m[k][l + 1] = (bf ||= bruteforce_match(t, k, password)) if update.call(t, k, l + 1, est)
          end
        end
      end

      # find sequence length with minimum guesses at position n-1
      optimal_l = g_log10[n - 1].min_by { |_, v| v }&.first
      total_guesses = optimal_l ? g[n - 1][optimal_l] : 1

      # backtrack to reconstruct sequence
      sequence = []
      k = n - 1
      l = optimal_l
      while k >= 0
        match = m[k][l]
        match.token ||= password.slice(match.i, match.j - match.i + 1)
        sequence.unshift(match.build)
        k = match.i - 1
        l -= 1
      end

      build_score(password, sequence, total_guesses)
    end

    # Compute guesses for a repeat match by recursively scoring the base token.
    #
    # @param match [MatchBuilder] a repeat match with base_token set
    # @return [Numeric] base_guesses * repeat_count
    def repeat_guesses(match)
      if match.base_guesses.nil?
        # The same base_token can appear in multiple distinct match objects when
        # a repeated token occurs at several positions in the password. Cache by
        # string so each unique base_token is scored at most once per scoring run.
        match.base_guesses = @repeat_cache[match.base_token] ||= begin
          base_matches = @omnimatch.matches(match.base_token, reference_year: @reference_year)
          most_guessable_match_sequence(match.base_token, base_matches).guesses
        end
      end
      match.base_guesses * match.repeat_count
    end

    private

    # Builds a bruteforce match covering a span of the password, with its guesses estimated.
    #
    # @param first [Integer] first position covered
    # @param last [Integer] last position covered
    # @param password [String]
    # @return [MatchBuilder]
    def bruteforce_match(first, last, password)
      MatchBuilder.new(pattern: 'bruteforce', i: first, j: last).tap { |match| estimate_guesses(match, password) }
    end

    # @param password [String]
    # @param sequence [Array<Match>]
    # @param guesses [Float]
    # @return [Score]
    def build_score(password, sequence, guesses)
      attack_times = estimate_attack_times(guesses)
      Score.new(
        password:,
        guesses:,
        sequence: sequence.freeze,
        crack_times_seconds: attack_times[:crack_times_seconds].freeze,
        crack_times_display: attack_times[:crack_times_display].freeze,
        score: guesses_to_score(guesses)
      )
    end
  end
end
