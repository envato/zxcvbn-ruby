# frozen_string_literal: true

require 'zxcvbn/case_helpers'
require 'zxcvbn/match_builder'

module Zxcvbn
  module Matchers
    # Matches any sequential segment of the lowercased password that appears in
    # a ranked dictionary.
    # @api private
    class Dictionary
      include CaseHelpers
      # @param name [String] dictionary identifier used in match results
      # @param ranked_dictionary [Hash{String => Integer}] lowercased word → rank
      # @param trie [Trie, nil] optional prefix trie for faster lookups
      def initialize(name, ranked_dictionary, trie = nil)
        @name = name
        @ranked_dictionary = ranked_dictionary
        @trie = trie
        @longest_word_length = ranked_dictionary.each_key.max_by(&:length)&.length || 0
      end

      # The length of the dictionary's longest word: no match is longer.
      # 0 for an empty dictionary.
      #
      # @return [Integer]
      attr_reader :longest_word_length

      # Returns all dictionary matches found in password.
      #
      # @param password [String]
      # @return [Array<MatchBuilder>] matches with pattern "dictionary"
      def matches(password)
        lowercased_password = downcase_preserving_length(password)

        if @trie
          trie_matches(password, lowercased_password)
        else
          hash_matches(password, lowercased_password)
        end
      end

      # Returns the dictionary matches that begin at index start of lowercased_password.
      #
      # @param lowercased_password [String] password with no uppercase characters
      # @param start [Integer] index the matches begin at
      # @return [Array<MatchBuilder>] matches with pattern "dictionary", shortest
      #   first, each with its token taken from lowercased_password
      def lowercase_matches_at(lowercased_password, start)
        if @trie
          @trie.search_prefixes(lowercased_password, start).map do |word, rank, i, j|
            build_match(word, word, i, j, rank)
          end
        else
          last = [start + @longest_word_length, lowercased_password.length].min - 1
          (start..last).filter_map do |j|
            word = lowercased_password.slice(start, j - start + 1)
            rank = @ranked_dictionary[word]
            build_match(word, word, start, j, rank) if rank
          end
        end
      end

      private

      def trie_matches(password, lowercased_password)
        results = []

        (0...password.length).each do |i|
          @trie.search_prefixes(lowercased_password, i).each do |word, rank, start, ending|
            results << build_match(word, password.slice(start, ending - start + 1), start, ending, rank)
          end
        end

        results
      end

      def hash_matches(password, lowercased_password)
        results = []
        password_length = password.length

        (0..password_length).each do |i|
          (i...password_length).each do |j|
            length = j - i + 1
            word = lowercased_password.slice(i, length)
            next unless @ranked_dictionary.key?(word)

            results << build_match(word, password.slice(i, length), i, j, @ranked_dictionary[word])
          end
        end

        results
      end

      def build_match(matched_word, token, start_pos, end_pos, rank)
        MatchBuilder.new(
          matched_word:,
          token:,
          i: start_pos,
          j: end_pos,
          rank:,
          pattern: 'dictionary',
          dictionary_name: @name
        )
      end
    end
  end
end
