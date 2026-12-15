# frozen_string_literal: true

module Boto
  module Orm
    module Decoder
      # Reads the text SQLite holds for a timestamp: "YYYY-MM-DD HH:MM:SS[.ffffff]" (UTC when there is no zone),
      # with "T" or a "Z" / "+HH:MM" zone too. It reads bytes instead of MatchData captures: one Time per value.
      module Temporal
        PATTERN = /\A\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?(?:Z|[+-]\d{2}:\d{2})?\z/
        CLOCK_END = 19 # "YYYY-MM-DD HH:MM:SS".length
        MICROSECOND_DIGITS = 6
        SECONDS_PER_HOUR = 3600
        SECONDS_PER_MINUTE = 60
        ZERO_BYTE = "0".ord
        NINE_BYTE = "9".ord
        DOT_BYTE = ".".ord
        PLUS_BYTE = "+".ord
        ZULU_BYTE = "Z".ord

        # Text without a zone is the clock of `zone` (UTC when nil); text with an offset or "Z" keeps its own instant.
        def self.parse_time(text, zone = nil)
          raise ArgumentError, "timestamp format not recognized" unless PATTERN.match?(text)

          zone_at = zone_start(text)
          return clock_time(text, zone, zone_at) if zone && zone_at == text.bytesize

          utc = Time.utc(
            number(text, 0, 4), number(text, 5, 2), number(text, 8, 2),
            number(text, 11, 2), number(text, 14, 2), number(text, 17, 2),
            microseconds(text, zone_at)
          )
          offset = offset_seconds(text, zone_at)
          offset.zero? ? utc : utc - offset
        end

        # Time.new takes the zone as a String offset or as an object (TZInfo) and resolves the gap and overlap itself.
        # The result is UTC, as every decoded time is.
        def self.clock_time(text, zone, zone_at)
          seconds = number(text, 17, 2) + Rational(microseconds(text, zone_at), 1_000_000)
          Time.new(number(text, 0, 4), number(text, 5, 2), number(text, 8, 2),
                   number(text, 11, 2), number(text, 14, 2), seconds, in: zone).getutc
        end

        # The zone starts at the first byte that is neither a digit nor the dot of the fraction.
        def self.zone_start(text)
          index = CLOCK_END
          index += 1 while fraction_byte?(text.getbyte(index))
          index
        end

        def self.fraction_byte?(byte)
          byte == DOT_BYTE || (!byte.nil? && byte.between?(ZERO_BYTE, NINE_BYTE))
        end

        # "5" is half a second: the digits are padded on the right, not read as an integer.
        def self.microseconds(text, zone_at)
          return 0 unless text.getbyte(CLOCK_END) == DOT_BYTE

          first = CLOCK_END + 1
          digits = zone_at - first
          number(text, first, digits) * (10**(MICROSECOND_DIGITS - digits))
        end

        def self.offset_seconds(text, zone_at)
          sign_byte = text.getbyte(zone_at)
          return 0 if sign_byte.nil? || sign_byte == ZULU_BYTE

          sign = sign_byte == PLUS_BYTE ? 1 : -1
          sign * ((number(text, zone_at + 1,
                          2) * SECONDS_PER_HOUR) + (number(text, zone_at + 4, 2) * SECONDS_PER_MINUTE))
        end

        # Callers check PATTERN first, so every byte read here is a digit.
        def self.number(text, from, length)
          value = 0
          length.times { |offset| value = (value * 10) + (text.getbyte(from + offset) - ZERO_BYTE) }
          value
        end
      end
    end
  end
end
