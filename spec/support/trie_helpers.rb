# frozen_string_literal: true

# Lists the words a trie finds in a text.
module TrieHelpers
  # @return [Array<Array(String, Integer, Integer, Integer)>] each word of the trie that begins at start in text,
  #   shortest first, as [word, rank, start, last]
  def words_at(trie, text, start)
    results = []
    trie.each_match(text.codepoints, start) { |last, rank| results << [text[start..last], rank, start, last] }
    results
  end
end
