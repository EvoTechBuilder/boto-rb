# frozen_string_literal: true

require "time"

module Boto
  module Telemetry
    module Browser
      # Groups the JS errors of a batch by fingerprint (class, message with the numbers folded, file:line of the source),
      # so a repeated failure is one entry with a count. Called under the collector's lock.
      class ErrorGroups
        LIMIT = 50
        MAX_MESSAGE = 500
        MAX_BROWSERS = 20
        DIGITS = /\d+/
        FOLDED_DIGITS = "N"
        # shortcut: the column is dropped from the location, so errors on one line group together.
        LOCATION = /\A(.*?):(\d+)(?::\d+)?\z/

        attr_reader :dropped

        def initialize(clock:, limit: LIMIT)
          @clock = clock
          @limit = limit
          @groups = {}
          @dropped = 0
        end

        def record(error, route:, browser:)
          location = location_of(error.source)
          key = fingerprint(error, location)
          now = timestamp
          group = @groups[key] || open_group(key, error, location, route, now)
          return @dropped += 1 unless group

          group[:count] += 1
          group[:last_at] = now
          count_browser(group[:browsers], browser)
        end

        # Returns the groups in batch format and starts the next batch empty.
        def drain
          groups = @groups.values
          @groups = {}
          groups
        end

        def take_dropped
          taken = @dropped
          @dropped = 0
          taken
        end

        private

        def fingerprint(error, location)
          folded = error.message.to_s.gsub(DIGITS, FOLDED_DIGITS)
          "#{error.kind}@#{location}: #{folded}"[0, MAX_MESSAGE]
        end

        def open_group(key, error, location, route, now)
          return nil if @groups.size >= @limit

          @groups[key] = {
            fingerprint: key, class: error.kind, message: error.message.to_s[0, MAX_MESSAGE], location:, route:,
            count: 0, first_at: now, last_at: now, backtrace: backtrace_of(error), browsers: {}
          }
        end

        def count_browser(browsers, browser)
          return if !browsers.key?(browser) && browsers.size >= MAX_BROWSERS

          browsers[browser] = browsers.fetch(browser, 0) + 1
        end

        def backtrace_of(error)
          error.stack ? error.stack.lines.map(&:chomp) : []
        end

        def location_of(source)
          return "" if source.nil? || source.empty?

          match = LOCATION.match(source)
          match ? "#{match[1]}:#{match[2]}" : source
        end

        def timestamp
          @clock.call.getutc.iso8601
        end
      end
    end
  end
end
