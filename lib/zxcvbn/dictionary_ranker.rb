# frozen_string_literal: true

require 'zxcvbn/case_helpers'

module Zxcvbn
  # Converts raw word lists into frequency-ranked dictionaries for matcher use.
  # @api private
  class DictionaryRanker
    # Ranks a word list; rank starts at 1 (most common).
    #
    # @param words [Array<String>] ordered words (most common first)
    # @return [Hash{String => Integer}] lowercased word → 1-based rank
    def self.rank_dictionary(words)
      words
        .each_with_index
        .with_object({}) do |(word, i), dictionary|
          dictionary[CaseHelpers.downcase_preserving_length(word)] = i + 1
        end
    end
  end
end
