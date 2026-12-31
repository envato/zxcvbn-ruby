# frozen_string_literal: true

require 'zxcvbn/dictionary_ranker'
require 'zxcvbn/trie'
require 'zxcvbn/matchers/dictionary'
require 'zxcvbn/matchers/l33t'
require 'zxcvbn/matchers/spatial'
require 'zxcvbn/matchers/digits'
require 'zxcvbn/matchers/repeat'
require 'zxcvbn/matchers/sequences'
require 'zxcvbn/matchers/year'
require 'zxcvbn/matchers/date'

module Zxcvbn
  # Runs all registered matchers against a password and aggregates results.
  #
  # Includes dictionary, l33t, spatial, digit, repeat, sequence, year, date,
  # and reverse-dictionary matchers. User-supplied word lists are wrapped in
  # transient matchers for each call to {#matches}.
  # @api private
  class Omnimatch
    # @param data [Data] loaded frequency lists and adjacency graphs
    def initialize(data)
      @data = data
      dicts = data.dictionaries
      @dictionary_matchers = dicts.ranked.map do |name, dictionary|
        Matchers::Dictionary.new(name, dictionary, dicts.tries[name]).freeze
      end.freeze
      @matchers = build_matchers.each(&:freeze).freeze
    end

    # Returns all matches found in the password across every registered matcher.
    #
    # @param password [String] the password to analyse
    # @param user_inputs [Array<String>] caller-supplied words to add as a dictionary
    # @param reference_year [Integer] year used by the date matcher to pick the closest
    #   candidate; shared with the scorer so both phases agree even across midnight
    # @return [Array<MatchBuilder>]
    def matches(password, user_inputs = [], reference_year: Time.now.year)
      user_dictionary = user_inputs.any? && user_input_dictionary(user_inputs, password)
      matchers = @matchers + user_input_matchers(user_dictionary)
      all_matches = matchers.flat_map do |matcher|
        case matcher
        when Matchers::Date
          matcher.matches(password, reference_year:)
        else
          matcher.matches(password)
        end
      end
      all_matches + reverse_dictionary_matches(password, user_dictionary)
    end

    private

    # Builds the dictionary matcher for one call's user inputs. It finds every input only in text no
    # longer than the password, since its trie can leave out the inputs longer than the password.
    def user_input_dictionary(user_inputs, password)
      ranked = DictionaryRanker.rank_dictionary(user_inputs)
      Matchers::Dictionary.new('user_inputs', ranked, user_input_trie(ranked, password))
    end

    # Returns a trie of the user inputs no longer than the password, or nil when looking each substring
    # of the password up in the user inputs costs less than building the trie.
    #
    # A word longer than the password can't match it, so the trie leaves it out. Building the trie
    # costs roughly as much as the lookups when the words it would hold total as many characters as
    # the password's length times the length of the longest of them. Up to that total the trie holds
    # all of them; past it, there is no trie. A password {Trie.searchable?} rejects gets no trie.
    def user_input_trie(ranked, password)
      return unless Trie.searchable?(password)

      length = password.length
      total = longest = 0
      ranked.each_key do |word|
        next if word.length > length

        total += word.length
        # longest <= length, so once total passes length * length it has passed length * longest.
        break if total > length * length

        longest = word.length if word.length > longest
      end
      Trie.from_ranked(ranked.select { |word, _| word.length <= length }) if total <= length * longest
    end

    def user_input_matchers(user_dictionary)
      return [] unless user_dictionary

      [user_dictionary, Matchers::L33t.new([user_dictionary])]
    end

    # Run dictionary matchers on the reversed password and flip match positions
    # back to the original password's coordinate space.
    #
    # This catches passwords like "drowssap" (reversed "password").
    # Each returned match has reversed: true and its token restored to the
    # original (un-reversed) form.
    #
    # @param password [String] the original password
    # @param user_dictionary [Matchers::Dictionary, false] the call's user-input matcher, or false without user inputs
    # @return [Array<MatchBuilder>] dictionary matches found in the reversed password
    def reverse_dictionary_matches(password, user_dictionary)
      reversed = password.reverse
      n = password.length

      matchers = @dictionary_matchers
      matchers += [user_dictionary] if user_dictionary

      matches = []
      matchers.each do |matcher|
        matcher.matches(reversed).each do |match|
          match.token    = match.token.reverse
          match.reversed = true
          old_i  = match.i
          old_j  = match.j
          match.i = n - 1 - old_j
          match.j = n - 1 - old_i
          matches << match
        end
      end
      matches
    end

    def build_matchers
      @dictionary_matchers + [
        Matchers::L33t.new(@dictionary_matchers),
        Matchers::Spatial.new(@data.adjacency_graphs),
        Matchers::Digits.new,
        Matchers::Repeat.new,
        Matchers::Sequences.new,
        Matchers::Year.new,
        Matchers::Date.new
      ]
    end
  end
end
