# frozen_string_literal: true

require "time"

module Boto
  module Telemetry
    # A sampled request and its spans. Span times come from the monotonic clock and are stored relative to the start.
    class Trace
      MAX_SPANS = 200

      attr_reader :trace_id, :span_id, :parent_id, :verb, :path, :started_at, :route, :status, :duration, :reason,
                  :spans, :dropped_spans

      # span_id is the id of the request span; the request log quotes it next to the trace_id.
      def initialize(trace_id:, parent_id:, verb:, path:, started_at:, clock:, span_id: TraceContext.new_span_id)
        @trace_id = trace_id
        @span_id = span_id
        @parent_id = parent_id
        @verb = verb
        @path = path
        @started_at = started_at
        @origin = clock.call
        @spans = []
        @dropped_spans = 0
      end

      def add_span(kind, name, started, finished)
        if @spans.size >= MAX_SPANS
          @dropped_spans += 1
          return
        end

        @spans << Span.new(kind:, name:, start: started - @origin, duration: finished - started)
      end

      def finish(route:, status:, duration:, reason:)
        @route = route
        @status = status
        @duration = duration
        @reason = reason
      end

      def to_h
        {
          trace_id:, parent_id:, verb:, route:, path:, status:,
          started_at: started_at.getutc.iso8601, duration:, reason:,
          spans: @spans.map(&:to_h)
        }
      end
    end
  end
end
