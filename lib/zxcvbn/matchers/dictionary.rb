# frozen_string_literal: true

require 'zxcvbn/case_helpers'
require 'zxcvbn/match_builder'

module Zxcvbn
  module Matchers
    # Matches any sequential segment of the lowercased password that appears in
    # its dictionary.
    # @api private
    class Dictionary
      include CaseHelpers
      # @param name [String] dictionary identifier used in match results
      # @param ranked_dictionary [Hash{String => Integer}, nil] lowercased word → rank; nil when trie
      #   holds every word of the dictionary
      # @param trie [Trie, nil] prefix trie of the dictionary's words; without ranked_dictionary, required
      #   and {Trie#ascii_only?}
      # @raise [ArgumentError] without ranked_dictionary, unless trie holds only ASCII words
      def initialize(name, ranked_dictionary, trie = nil)
        unless ranked_dictionary || trie&.ascii_only?
          raise ArgumentError, 'a dictionary without a ranked dictionary needs a trie of only ASCII words'
        end

        @name = name
        @ranked_dictionary = ranked_dictionary
        @trie = trie
        @longest_word_length =
          if ranked_dictionary
            ranked_dictionary.each_key.max_by(&:length)&.length || 0
          else
            trie.longest_word_length
          end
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

        if (codepoints = trie_codepoints(lowercased_password))
          trie_matches(password, lowercased_password, codepoints)
        elsif @ranked_dictionary
          hash_matches(password, lowercased_password)
        else
          []
        end
      end

      # Returns the dictionary matches that begin at index start of lowercased_password.
      #
      # @param lowercased_password [String] password with no uppercase characters
      # @param start [Integer] index the matches begin at
      # @param codepoints [Array<Integer>, nil] {Trie.search_codepoints} of lowercased_password; a caller
      #   that searches several positions of one password can compute them once and pass them to each call
      # @return [Array<MatchBuilder>] matches with pattern "dictionary", shortest first, each with its token
      #   taken from lowercased_password
      def lowercase_matches_at(lowercased_password, start, codepoints = nil)
        if (codepoints = trie_codepoints(lowercased_password, codepoints))
          results = []
          @trie.each_match(codepoints, start) do |last, rank|
            word = lowercased_password.slice(start, last - start + 1)
            results << build_match(word, word, start, last, rank)
          end
          results
        elsif @ranked_dictionary
          last = [start + @longest_word_length, lowercased_password.length].min - 1
          (start..last).filter_map do |j|
            word = lowercased_password.slice(start, j - start + 1)
            rank = @ranked_dictionary[word]
            build_match(word, word, start, j, rank) if rank
          end
        else
          []
        end
      end

      private

      # Returns the codepoints to search the trie with, or nil when lowercased_password is looked up in
      # the ranked dictionary instead. A trie beside a ranked dictionary can leave out the words
      # {Trie.searchable?} rejects, so it searches only text that method accepts; a trie without one
      # holds only ASCII words, which it finds in text of any ASCII-compatible encoding.
      def trie_codepoints(lowercased_password, codepoints = nil)
        return unless @trie && (@ranked_dictionary.nil? || Trie.searchable?(lowercased_password))

        codepoints || Trie.search_codepoints(lowercased_password)
      end

      def trie_matches(password, lowercased_password, codepoints)
        results = []

        (0...password.length).each do |start|
          @trie.each_match(codepoints, start) do |last, rank|
            length = last - start + 1
            results << build_match(lowercased_password.slice(start, length), password.slice(start, length),
                                   start, last, rank)
          end
        end

        results
      end

      def hash_matches(password, lowercased_password)
        results = []
        password_length = password.length

        (0...password_length).each do |i|
          last = [i + @longest_word_length, password_length].min - 1
          (i..last).each do |j|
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
