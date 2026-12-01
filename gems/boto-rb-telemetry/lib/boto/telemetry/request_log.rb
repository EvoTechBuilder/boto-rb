# frozen_string_literal: true

require "json"

module Boto
  module Telemetry
    # Builds the one-line JSON log entry written for each request. It runs on every request, so the line is one
    # string interpolation: the values that repeat (project, method, route, status, millisecond) are JSON-encoded
    # once and reused, and only what the client sends (path, query) is escaped, and only when it needs it.
    class RequestLog
      SERVER_ERROR_STATUS = 500
      MILLISECONDS = 1000.0
      MS_PER_SECOND = 1000
      SECOND_FORMAT = "%FT%T"
      INFO = "info"
      ERROR = "error"
      NULL = "null"
      NEEDS_ESCAPE = /["\\\x00-\x1f\x7f]/
      MILLISECOND_TEXT = Array.new(MS_PER_SECOND) { format("%03d", _1).freeze }.freeze
      CAPACITY = 256
      TIME_OPEN = %({"time":")
      DOT = "."
      LEVEL_OPEN = %(Z","level":")
      PROJECT_OPEN = %(","project":)
      METHOD_OPEN = %(,"method":)
      ROUTE_OPEN = %(,"route":)
      PATH_OPEN = %(,"path":)
      QUERY_OPEN = %(,"query":)
      STATUS_OPEN = %(,"status":)
      DURATION_OPEN = %(,"duration_ms":)
      TRACE_OPEN = %(,"trace_id":")
      SPAN_OPEN = %(","span_id":")
      QUOTE = %(")
      CLOSE = "}\n"
      # Bounds the reused encodings of method and route; past it they are encoded on each line.
      CACHE_LIMIT = 1024

      def initialize(filter:)
        @filter = filter
        @second = nil
        @second_text = nil
        @encoded = {}
        @statuses = {}
      end

      # time is the wall clock in milliseconds since the epoch; duration is in seconds. The line ends with "\n".
      def line(project:, method:, path:, query:, route:, status:, duration:, trace_id:, span_id:, time:)
        text = String.new(capacity: CAPACITY, encoding: Encoding::UTF_8)
        text << TIME_OPEN << second_text(time / MS_PER_SECOND) << DOT << MILLISECOND_TEXT[time % MS_PER_SECOND]
        text << LEVEL_OPEN << level(status) << PROJECT_OPEN << encoded(project) << METHOD_OPEN << encoded(method)
        text << ROUTE_OPEN << encoded(route) << PATH_OPEN
        append_escaped(text, path)
        append_query(text, query)
        text << STATUS_OPEN << status_text(status) << DURATION_OPEN << (duration * MILLISECONDS).round(1).to_s
        text << TRACE_OPEN << trace_id << SPAN_OPEN << span_id << QUOTE if trace_id
        text << CLOSE
      end

      private

      def level(status) = status >= SERVER_ERROR_STATUS ? ERROR : INFO

      def append_query(text, query)
        masked = @filter.query(query)
        return if masked.nil? || masked.empty?

        text << QUERY_OPEN
        append_escaped(text, masked)
      end

      # Values from a bounded set (project, method of a matched route, declared route), encoded once each.
      def encoded(value)
        return NULL if value.nil?

        @encoded[value] || remember(@encoded, value, JSON.generate(value).freeze)
      end

      # Values from the client: copied as they are unless they hold a character JSON must escape.
      def append_escaped(text, value)
        return text << JSON.generate(value) if NEEDS_ESCAPE.match?(value)

        text << QUOTE << value << QUOTE
      end

      def status_text(status) = @statuses[status] || remember(@statuses, status, status.to_s.freeze)

      def remember(cache, key, value)
        cache[key] = value if cache.size < CACHE_LIMIT
        value
      end

      # Formatted once per second: the requests of the same second share it.
      def second_text(second)
        return @second_text if second == @second

        @second = second
        @second_text = Time.at(second).utc.strftime(SECOND_FORMAT)
      end
    end
  end
end
