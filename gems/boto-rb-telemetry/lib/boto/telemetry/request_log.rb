# frozen_string_literal: true

require "json"

module Boto
  module Telemetry
    # Builds the one-line JSON log entry written for each request.
    class RequestLog
      SERVER_ERROR_STATUS = 500
      MILLISECONDS = 1000.0
      TIME_FORMAT = "%FT%T.%LZ"

      def initialize(filter:)
        @filter = filter
      end

      # duration is in seconds, as returned by Process.clock_gettime.
      def line(project:, method:, path:, query:, route:, status:, duration:, trace_id:, span_id:, time:)
        entry = {
          time: format_time(time), level: level(status), project: project,
          method: method, route: route, path: path
        }
        add_query(entry, query)
        entry[:status] = status
        entry[:duration_ms] = (duration * MILLISECONDS).round(1)
        entry[:trace_id] = trace_id if trace_id
        entry[:span_id] = span_id if span_id
        JSON.generate(entry)
      end

      private

      def add_query(entry, query)
        masked = @filter.query(query)
        entry[:query] = masked unless masked.to_s.empty?
      end

      def level(status)
        status >= SERVER_ERROR_STATUS ? "error" : "info"
      end

      def format_time(time)
        time.getutc.strftime(TIME_FORMAT)
      end
    end
  end
end
