# frozen_string_literal: true

module Boto
  class Stream
    # Reads the Last-Event-ID header a reconnecting client sends. Unusable values read as nil; never raises.
    module LastEventId
      MAX_BYTES = 256
      MAX_DIGITS = 18
      FORBIDDEN_BYTES = /[\r\n\0]/
      INTEGER = /\A(?:0|[1-9]\d{0,#{MAX_DIGITS - 1}})\z/

      module_function

      # Matches on the binary copy so an invalid UTF-8 header cannot raise from the regex.
      def parse(raw)
        return nil if raw.nil? || raw.empty?

        bytes = raw.b
        return bytes.to_i if bytes.match?(INTEGER)
        return nil if raw.bytesize > MAX_BYTES || bytes.match?(FORBIDDEN_BYTES)

        raw.dup.freeze
      end
    end
  end
end
