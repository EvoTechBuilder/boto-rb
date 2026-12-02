# frozen_string_literal: true

module Boto
  module Telemetry
    module Browser
      # Masks what must not leave the browser in an error message or stack: sensitive query pairs,
      # e-mails and long digit runs. Works line by line, so a masked value never swallows the next line.
      class Scrubber
        # Bounded repetitions keep the match linear on hostile input.
        EMAIL_PATTERN = /[\w.%+-]{1,64}@[A-Za-z0-9-]{1,63}(?:\.[A-Za-z0-9-]{1,63})+/
        # 8 or more digits, optionally split by a space, dot or hyphen (cards, CPF). Short runs like 1:48211 stay.
        LONG_NUMBER_PATTERN = /\d(?:[ .-]?\d){7,}/
        EMAIL_MASK = "[email]"
        NUMBER_MASK = "[number]"
        LINE_SEPARATOR = "\n"

        def initialize(filter:)
          @filter = filter
        end

        def call(text)
          text.split(LINE_SEPARATOR, -1).map { |line| scrub_line(line) }.join(LINE_SEPARATOR)
        end

        private

        def scrub_line(line)
          masked = @filter.query(line).gsub(EMAIL_PATTERN, EMAIL_MASK)
          masked.gsub(LONG_NUMBER_PATTERN, NUMBER_MASK)
        end
      end
    end
  end
end
