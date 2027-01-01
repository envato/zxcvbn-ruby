# frozen_string_literal: true

require 'json'
require 'pathname'
require 'zxcvbn/dictionary_ranker'
require 'zxcvbn/trie'

module Zxcvbn
  # Holds all loaded frequency lists, adjacency graphs, tries, and graph stats
  # used by the matchers and scorer.
  #
  # @attr_reader adjacency_graphs [Hash{String => Hash}] keyboard adjacency data
  # @attr_reader graph_stats [Hash{String => Hash}] precomputed average degree and key count
  # @attr_reader dictionaries [#ranked, #tries] consistent snapshot of every list's trie and the
  #   word → rank maps of the lists added with {#add_word_list}; read both from one snapshot to see
  #   them in sync
  # @api private
  class Data
    DATA_PATH = Pathname(File.expand_path('../../data', __dir__))
    private_constant :DATA_PATH

    # Consistent snapshot of every list's trie and the word → rank maps of the lists added with
    # {#add_word_list}.
    Dictionaries = ::Data.define(:ranked, :tries) do
      def inspect = "#<#{self.class}:0x#{__id__.to_s(16)}>"
    end
    private_constant :Dictionaries

    # Names of the built-in word lists, each read from the file of the same name.
    BUILT_IN_LISTS = %w[english_wikipedia female_names male_names passwords surnames us_tv_and_film].freeze
    private_constant :BUILT_IN_LISTS

    # Built-in dictionary names and the reserved per-call key.
    # These names cannot be passed to {TesterBuilder#add_word_list}.
    RESERVED_NAMES = [*BUILT_IN_LISTS, 'user_inputs'].freeze

    # Loads all built-in frequency lists and adjacency graphs from disk.
    def initialize
      tries = BUILT_IN_LISTS.to_h { |name| [name, read_trie("#{name}.txt").freeze] }.freeze
      @dictionaries = Dictionaries.new(ranked: {}.freeze, tries:)
      @adjacency_graphs =
        JSON.parse(DATA_PATH.join('adjacency_graphs.json').read)
            .tap { |gs| gs.each_value { |g| g.each_value { |a| a.each(&:freeze).freeze }.freeze } }
            .freeze
      @graph_stats = compute_graph_stats.each_value(&:freeze).freeze
    end

    attr_reader :adjacency_graphs, :graph_stats, :dictionaries

    def inspect = "#<#{self.class}:0x#{__id__.to_s(16)}>"

    # @return [Hash{String => Hash{String => Integer}}] word → rank maps of the lists added with
    #   {#add_word_list}; the built-in lists have only tries
    def ranked_dictionaries = @dictionaries.ranked

    # @return [Hash{String => Trie}] prefix tries per dictionary
    def dictionary_tries = @dictionaries.tries

    # Adds a custom word list and builds a trie for it.
    #
    # @param name [String] dictionary name (used as a key in {#ranked_dictionaries})
    # @param list [Array<String>] ordered words (most common first)
    # @return [void]
    def add_word_list(name, list)
      ranked_dict = DictionaryRanker.rank_dictionary(list.select { |w| w.is_a?(String) }).freeze
      trie = Trie.from_ranked(ranked_dict).freeze
      @dictionaries = @dictionaries.with(
        ranked: @dictionaries.ranked.merge(name => ranked_dict).freeze,
        tries: @dictionaries.tries.merge(name => trie).freeze
      )
    end

    private

    # Builds a trie of a built-in word list, ranking its words from 1 in the order they appear. Every
    # word must be ASCII: a {Matchers::Dictionary} without a ranked dictionary takes only such a trie.
    # The file is read as bytes, so the process's default internal encoding can't transcode it.
    def read_trie(file)
      text = DATA_PATH.join('frequency_lists', file).binread
      raise "#{file} holds words that aren't ASCII" unless text.ascii_only?

      trie = Trie.new
      text.downcase.split.each_with_index { |word, i| trie.insert(word, i + 1) }
      trie
    end

    def compute_graph_stats
      stats = {}
      @adjacency_graphs.each do |graph_name, graph|
        degrees = graph.map { |_, neighbors| neighbors.compact.size }
        sum = degrees.inject(0, :+)
        average_degree = sum.to_f / graph.size
        starting_positions = graph.length

        stats[graph_name] = {
          average_degree:,
          starting_positions:
        }
      end
      stats
    end
  end
end
