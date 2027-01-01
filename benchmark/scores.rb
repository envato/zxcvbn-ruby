# frozen_string_literal: true

require 'fileutils'
require 'json'
require 'zxcvbn'
require_relative 'environment'
require_relative 'timing'

# Checks that a change leaves scores unchanged. With --save, scores a generated
# corpus of passwords and saves every result as the baseline; without it, scores
# the baseline's passwords again and compares each result, field by field,
# values and types alike.
#
#   ruby -Ilib benchmark/scores.rb --save   # score the corpus, and save the results as the baseline
#   ruby -Ilib benchmark/scores.rb          # score the baseline's passwords, and compare
#
# Exits with status 1 when no baseline is saved, the baseline is incomplete, the
# year differs from the baseline's or changes during the run, or a score differs. Passwords in the
# current corpus that the baseline lacks are reported and not scored.
class ScoresBenchmark
  # Where --save writes the results, and where later runs read them back.
  BASELINE_PATH = File.expand_path('../tmp/benchmark/scores.tsv', __dir__)

  # The directory of word lists the corpus draws from.
  FREQUENCY_LISTS_PATH = File.expand_path('../data/frequency_lists', __dir__)

  # Seed for the corpus, so every run generates the same passwords from the same word lists.
  SEED = 2026

  # Words added to the tester as a custom word list, and used in the corpus.
  CUSTOM_WORDS = %w[acme envato widget corp marketplace].freeze

  # Endings appended to words to make compound passwords.
  SUFFIXES = ['', '1', '123', '!', '2019', '1987', '13/02/1997', '02-12-97', '111111', '!@#', 'qwerty', 'abc'].freeze

  # Characters swapped in to make l33t variants. Kept separate from
  # Zxcvbn::Matchers::L33t::L33T_TABLE, so that a change to the library's table
  # can't change the corpus.
  L33T = {
    'a' => %w[4 @], 'b' => %w[8], 'c' => %w[( { \[ <], 'e' => %w[3], 'g' => %w[6 9], 'i' => %w[1 ! |],
    'l' => %w[1 | 7], 'o' => %w[0], 's' => %w[$ 5], 't' => %w[+ 7], 'x' => %w[%], 'z' => %w[2]
  }.freeze

  # Passwords added as they are: common passwords, keyboard walks (turning,
  # shifted and on the keypad), sequences, repeats, non-ASCII text and edge cases.
  FIXED_PASSWORDS = [
    '', ' ', 'qwertyuiop', 'asdfghjkl', 'zxcvbnm', '1qaz2wsx', 'qazwsxedc', '!QAZ2wsx', '147258369', 'poiuytrewq',
    'mju7ytgb', 'rfvbgtyhn', 'bgtyhnmju', ',lp0okm', ';lkjhgf', 'poiu;lkj/.,m', 'zaq1@WSX', '#EDCvfr$',
    'ZAQ!XSW@', 'nhy^bgt%', 'ZXCVBNM<>?', '~!@#$%^&*()_+', '1@3$5^7*9)', '8520147', '+963.0',
    'ABCDEF', 'ZYXWVU', 'MNOPQRST', '13579',
    'ab' * 40, 'a' * 80, '1!|7' * 12, '4@' * 30, 'abcabcabc' * 6, 'aB1!' * 16, '1234567890' * 6,
    'passwordpasswordpassword', 'p@ssw0rdp@ssw0rd', 'drowssap', 'DROWSSAP1',
    'İstanbul4', 'ΣΟΦΟΣ123', 'pässwörd1', 'пароль123'
  ].freeze

  # Units repeated to make long repeat passwords.
  REPEAT_UNITS = %w[ab abc qwerty 4@ x p@ss].freeze

  # The longest password the tester accepts, and the longest the corpus generates.
  MAX_LENGTH = 256

  # Number of differing passwords whose changed fields are printed.
  MISMATCHES_SHOWN = 5

  # @param save [Boolean] whether to save the results as the baseline instead of comparing
  # @param baseline_path [String] the baseline file to write or read
  # @param corpus [Array<Array(String, Array<String>)>, nil] the passwords, each with its
  #   user inputs, to save or to look for in the baseline; nil generates the corpus
  def initialize(save:, baseline_path: BASELINE_PATH, corpus: nil)
    @save = save
    @baseline_path = baseline_path
    @corpus = corpus
    @tester = Zxcvbn.tester_builder.add_word_list('custom', CUSTOM_WORDS).max_password_length(MAX_LENGTH).build
  end

  # Saves the corpus's scores as the baseline, or scores the baseline's
  # passwords again and compares the results.
  # @return [Boolean] true when saved, or when the baseline has this year's
  #   scores and every one of its passwords scores the same
  def run
    year = Time.now.year
    @save ? save(year) : compare(year)
  end

  private

  def save(year)
    environment = BenchmarkEnvironment.describe
    BenchmarkEnvironment.report_save(environment)
    results = corpus.to_h { |password, user_inputs| result(password, user_inputs) }
    return false unless year_unchanged?(year)

    write_baseline({ 'reference_year' => year, 'passwords' => results.size, 'environment' => environment }, results)
    puts "Scored #{results.size} passwords. Saved as the baseline: #{@baseline_path}"
    true
  end

  # Writes to a temporary file and renames it over the baseline, so that an
  # interrupted save leaves the previous baseline whole.
  def write_baseline(header, results)
    FileUtils.mkdir_p(File.dirname(@baseline_path))
    temporary_path = "#{@baseline_path}.tmp"
    File.open(temporary_path, 'w:UTF-8') do |file|
      file.puts JSON.generate(header)
      results.each { |key, fields| file.puts "#{key}\t#{fields}" }
    end
    File.rename(temporary_path, @baseline_path)
  end

  def compare(year)
    header, baseline = load_baseline
    return false unless baseline

    BenchmarkEnvironment.report_compare(header['environment'], BenchmarkEnvironment.describe)
    return false unless same_reference_year?(header['reference_year'], year)

    return false unless complete?(header, baseline)

    results = baseline.keys.to_h { |key| [key, result(*JSON.parse(key)).last] }
    return false unless year_unchanged?(year)

    differing = results.reject { |key, fields| baseline[key] == fields }
    report(results.size, differing, unscored_count(baseline), baseline)
    differing.empty?
  end

  # @return [Array<Array(String, Array<String>)>] each password with the user inputs scored alongside it
  def corpus
    @corpus ||= generate_corpus
  end

  def generate_corpus
    @random = Random.new(SEED)
    entries = word_passwords
    entries += generated_passwords.map { |password| [password, []] }
    # The baseline stores passwords as UTF-8 JSON, which holds no other encoding's non-ASCII characters,
    # so it leaves out the timed passwords that have them.
    entries += TimingBenchmark::CASES.filter_map do |kase|
      password = kase.password
      [password, kase.user_inputs] if password.encoding == Encoding::UTF_8 || password.ascii_only?
    end
    entries.uniq
  end

  # Variants of dictionary and custom words.
  def word_passwords
    words = sample('passwords.txt', 1_000) + sample('english_wikipedia.txt', 600) + sample('surnames.txt', 400)
    entries = words.each_with_index.flat_map do |word, index|
      user_inputs = (index % 5).zero? ? [word.capitalize, words[index - 1]] : []
      variants(word).map { |password| [password, user_inputs] }
    end
    entries + CUSTOM_WORDS.flat_map { |word| variants(word) }.map { |password| [password, []] }
  end

  def generated_passwords
    printable = (32..126).map(&:chr)
    alphanumeric = [*'a'..'z', *'A'..'Z', *'0'..'9']
    Array.new(1_500) { random_string(printable, 1..40) } +
      Array.new(300) { random_string(%w[1 ! | 7 4 @ 3 0 $ 5 + 2 8 6 9 % ( < a e i l o s t], 4..30) } +
      Array.new(300) { random_string(%w[0 1 2 3 4 5 6 7 8 9 / - . _], 4..24) } +
      FIXED_PASSWORDS + long_passwords(printable, alphanumeric)
  end

  # Long passwords, up to {MAX_LENGTH}, where scoring is slowest.
  def long_passwords(printable, alphanumeric)
    long = 81..MAX_LENGTH
    words = sample('english_wikipedia.txt', 2_000)
    Array.new(30) { random_string(alphanumeric, long) } +
      Array.new(30) { Array.new(60) { words.sample(random: @random) }.join(' ')[0, @random.rand(long)] } +
      Array.new(10) { random_string(printable, long) } +
      REPEAT_UNITS.map { |unit| (unit * MAX_LENGTH)[0, @random.rand(long)] }
  end

  def sample(file, count)
    File.readlines(File.join(FREQUENCY_LISTS_PATH, file), chomp: true).sample(count, random: @random)
  end

  def variants(word)
    [
      word, word.capitalize, word.upcase, word.reverse, l33t(word, 0.6),
      word.capitalize + SUFFIXES.sample(random: @random),
      "#{l33t(word, 0.5)}#{SUFFIXES.sample(random: @random)}#{word.reverse.capitalize}",
      word.chars.map { |char| @random.rand < 0.3 ? char.upcase : char }.join + word.reverse
    ]
  end

  def l33t(word, probability)
    word.chars.map do |char|
      subs = L33T[char]
      subs && @random.rand < probability ? subs.sample(random: @random) : char
    end.join
  end

  def random_string(chars, lengths)
    Array.new(@random.rand(lengths)) { chars.sample(random: @random) }.join
  end

  # @return [Array(String, String)] the baseline key, the password and user
  #   inputs as JSON; and the score's fields, marshalled and Base64-encoded so
  #   that a change of type (a Symbol for a String, say) or of hash order counts
  #   as a difference
  def result(password, user_inputs)
    score = @tester.test(password, user_inputs)
    fields = score.to_h.except(:password, :calc_time).merge(
      sequence: score.sequence.map { |match| match.to_h.compact },
      feedback: score.feedback.to_h
    )
    [JSON.generate([password, user_inputs]), [Marshal.dump(utf8_strings(fields))].pack('m0')]
  end

  # @return [Object] the value with every string in it tagged UTF-8, so that a
  #   string's encoding alone doesn't count as a difference
  def utf8_strings(value)
    case value
    when Hash then value.to_h { |key, item| [utf8_strings(key), utf8_strings(item)] }
    when Array then value.map { |item| utf8_strings(item) }
    when String then value.dup.force_encoding(Encoding::UTF_8)
    else value
    end
  end

  # @return [Hash] the fields a baseline line or a result holds
  def unmarshal(fields)
    Marshal.load(fields.unpack1('m0')) # rubocop:disable Security/MarshalLoad
  end

  def load_baseline
    unless File.exist?(@baseline_path)
      puts "No baseline at #{@baseline_path}. Save one on the base branch with `rake benchmark:baseline`."
      return
    end

    header, *lines = File.readlines(@baseline_path, chomp: true, encoding: Encoding::UTF_8)
    [JSON.parse(header), lines.to_h { |line| line.split("\t", 2) }]
  end

  def same_reference_year?(baseline_year, year)
    return true if baseline_year == year

    puts 'Year and date scores depend on the current year, which has changed since the baseline was saved. ' \
         'Save the baseline again.'
    false
  end

  def complete?(header, baseline)
    return true if baseline.any? && baseline.size == header['passwords']

    puts "The baseline holds #{baseline.size} of #{header['passwords'].inspect} passwords. Save the baseline again."
    false
  end

  def year_unchanged?(year)
    return true if Time.now.year == year

    puts 'The year changed while scoring, so year and date scores are mixed. Run again.'
    false
  end

  # @return [Integer, nil] the number of passwords in the current corpus that
  #   the baseline lacks, or nil when the corpus can't be generated
  def unscored_count(baseline)
    corpus.count { |password, user_inputs| !baseline.key?(JSON.generate([password, user_inputs])) }
  rescue SystemCallError => e
    puts "Couldn't generate the current corpus to compare it with the baseline's: #{e.message}"
    nil
  end

  def report(total, differing, unscored, baseline)
    puts "Scored the baseline's #{total} passwords: #{differing.size} differ."
    if unscored&.positive?
      puts "#{unscored} passwords in the current corpus are not in the baseline, so they were not scored. " \
           "The corpus comes from the benchmark scripts and data/, which differ from the baseline's."
    end
    differing.first(MISMATCHES_SHOWN).each do |key, fields|
      password, user_inputs = JSON.parse(key)
      puts
      puts "#{password.inspect}, user inputs #{user_inputs.inspect}"
      print_differences(unmarshal(baseline[key]), unmarshal(fields))
    end
  end

  def print_differences(baseline, current)
    (baseline.keys | current.keys).each do |field|
      next if Marshal.dump(baseline[field]) == Marshal.dump(current[field])

      puts "  #{field}"
      puts "    baseline: #{baseline[field].inspect}"
      puts "    current:  #{current[field].inspect}"
    end
  end
end

exit(ScoresBenchmark.new(save: ARGV.include?('--save')).run) if $PROGRAM_NAME == __FILE__
