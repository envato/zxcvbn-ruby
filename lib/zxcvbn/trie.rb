# frozen_string_literal: true

module Zxcvbn
  # A trie (prefix tree) of ranked words, which finds every word that begins at a given position of a text.
  # It holds only text that {.searchable?} accepts, and finds words correctly only in such text.
  #
  # @see https://en.wikipedia.org/wiki/Trie
  # @api private
  class Trie
    # Number of bits that hold a codepoint in an edge key; every Unicode codepoint fits.
    CODEPOINT_BITS = 21
    private_constant :CODEPOINT_BITS

    # Builds a trie from a ranked dictionary hash, leaving out the words {.searchable?} rejects.
    # @param ranked_dictionary [Hash{String => Integer}] word → rank
    # @return [Trie]
    def self.from_ranked(ranked_dictionary)
      trie = new
      ranked_dictionary.each { |word, rank| trie.insert(word, rank) if searchable?(word) }
      trie
    end

    # Whether a trie can hold or search text: true when it is valid UTF-8 or ASCII only, where each
    # codepoint is the character's Unicode codepoint. In other encodings a codepoint is the encoding's own
    # number, which can equal the Unicode codepoint of a different character.
    #
    # @param text [String]
    # @return [Boolean]
    def self.searchable?(text)
      (text.encoding == Encoding::UTF_8 && text.valid_encoding?) || text.ascii_only?
    end

    def initialize
      # Child node of each edge, keyed by (parent node << CODEPOINT_BITS) | codepoint. Nodes are
      # numbered, and the root is 0.
      @children = {}
      # Rank of the word that ends at each node, or nil where none does.
      @ranks = [nil]
    end

    # Inserts a word with its rank. Inserting a word again replaces its rank. An empty word is never found.
    #
    # @param word [String] the word to insert
    # @param rank [Integer] the word's rank, 1 for the most common
    # @return [void]
    # @raise [ArgumentError] if {.searchable?} rejects word
    def insert(word, rank)
      raise ArgumentError, "a trie can't hold text in #{word.encoding}" unless Trie.searchable?(word)

      node = 0
      word.each_codepoint do |codepoint|
        node = @children[(node << CODEPOINT_BITS) | codepoint] ||= add_node
      end
      @ranks[node] = rank
    end

    # Yields the last index and rank of each word of the trie that begins at index start of a text, shortest first.
    #
    # @param codepoints [Array<Integer>] the codepoints of a text {.searchable?} accepts
    # @param start [Integer] index the words begin at
    # @yieldparam last [Integer] index of the word's last character
    # @yieldparam rank [Integer] the word's rank
    # @return [void]
    def each_match(codepoints, start)
      children = @children
      ranks = @ranks
      node = 0
      index = start
      length = codepoints.length
      while index < length
        node = children[(node << CODEPOINT_BITS) | codepoints[index]]
        break unless node

        rank = ranks[node]
        yield index, rank if rank
        index += 1
      end
    end

    def inspect = "#<#{self.class}:0x#{__id__.to_s(16)}>"

    def freeze
      @children.freeze
      @ranks.freeze
      super
    end

    private

    # Adds a node with no rank and returns its number.
    def add_node
      @ranks << nil
      @ranks.length - 1
    end
  end
end
