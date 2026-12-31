# frozen_string_literal: true

require 'stringio'

# Captures what code prints, for specs of scripts that report on standard output.
module OutputHelpers
  # @return [Array(Object, String)] what the block returned, and what it printed
  def capture_stdout
    original = $stdout
    $stdout = StringIO.new
    result = yield
    [result, $stdout.string]
  ensure
    $stdout = original
  end
end
