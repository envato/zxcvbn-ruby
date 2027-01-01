# frozen_string_literal: true

module Zxcvbn
  # A trie (prefix tree) of ranked words, which finds every word that begins at a given position of a text.
  # It holds only text that {.searchable?} accepts, and finds words in such text. When every word it holds
  # is ASCII ({#ascii_only?}), it also finds them in the {.ascii_codepoints} of text in another encoding.
  #
  # @see https://en.wikipedia.org/wiki/Trie
  # @api private
  class Trie
    # Number of bits that hold a codepoint in an edge key; every Unicode codepoint fits.
    CODEPOINT_BITS = 21

    # Stands in for every non-ASCII character in {.ascii_codepoints}: it fits an edge key, but no
    # Unicode character has it, so no word contains it.
    NON_ASCII = 0x110000

    private_constant :CODEPOINT_BITS, :NON_ASCII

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

    # Returns codepoints of text in any ASCII-compatible encoding, including text {.searchable?} rejects,
    # for searching a trie that holds only ASCII words. An ASCII character keeps its codepoint; every
    # other character, invalid bytes included, gets one that no word contains.
    #
    # @param text [String]
    # @return [Array<Integer>, nil] nil when the encoding isn't ASCII-compatible: then no substring
    #   of the text equals an ASCII word
    def self.ascii_codepoints(text)
      return unless text.encoding.ascii_compatible?

      text.each_char.map { |char| char.ascii_only? ? char.ord : NON_ASCII }
    end

    # Returns the codepoints to search text with: its own when {.searchable?} accepts it, otherwise its
    # {.ascii_codepoints}, which only a trie of ASCII words can search. A caller that searches one text
    # several times computes them once.
    #
    # @param text [String]
    # @return [Array<Integer>, nil] nil when {.ascii_codepoints} is
    def self.search_codepoints(text)
      searchable?(text) ? text.codepoints : ascii_codepoints(text)
    end

    def initialize
      # Child node of each edge, keyed by (parent node << CODEPOINT_BITS) | codepoint. Nodes are
      # numbered, and the root is 0.
      @children = {}
      # Rank of the word that ends at each node, or nil where none does.
      @ranks = [nil]
      @longest_word_length = 0
      @ascii_only = true
    end

    # The length of the trie's longest word: no word it finds is longer. 0 for an empty trie.
    #
    # @return [Integer]
    attr_reader :longest_word_length

    # Whether every word the trie holds is ASCII, so that it can search the {.ascii_codepoints} of text
    # {.searchable?} rejects. True for an empty trie.
    #
    # @return [Boolean]
    def ascii_only? = @ascii_only

    # Inserts a word with its rank. Inserting a word again replaces its rank. An empty word is never found.
    #
    # @param word [String] the word to insert
    # @param rank [Integer] the word's rank, 1 for the most common
    # @return [void]
    # @raise [ArgumentError] if {.searchable?} rejects word
    def insert(word, rank)
      raise ArgumentError, "a trie can't hold text in #{word.encoding}" unless Trie.searchable?(word)

      node = 0
      length = 0
      word.each_codepoint do |codepoint|
        node = @children[(node << CODEPOINT_BITS) | codepoint] ||= add_node
        length += 1
      end
      @ranks[node] = rank
      @longest_word_length = length if length > @longest_word_length
      @ascii_only &&= word.ascii_only?
    end

    # Yields the last index and rank of each word of the trie that begins at index start of a text, shortest first.
    #
    # @param codepoints [Array<Integer>] the codepoints of a text {.searchable?} accepts or, when
    #   {#ascii_only?}, the {.ascii_codepoints} of any text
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
