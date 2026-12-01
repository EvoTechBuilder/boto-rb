# frozen_string_literal: true

require "securerandom"

module Boto
  module Telemetry
    # Reads the W3C `traceparent` header (version 00 only) and creates ids for new traces and spans.
    module TraceContext
      VERSION = "00"
      TRACE_ID_BYTES = 16
      SPAN_ID_BYTES = 8
      PATTERN = /\A#{VERSION}-(\h{32})-(\h{16})-\h{2}\z/
      ZERO_ID = /\A0+\z/

      module_function

      # Returns [trace_id, parent_id] or nil when the header is missing or invalid.
      def parse(header)
        match = header && PATTERN.match(header)
        return nil unless match

        trace_id, parent_id = match.captures
        return nil if zero?(trace_id) || zero?(parent_id)

        [trace_id, parent_id]
      end

      def new_trace_id
        SecureRandom.hex(TRACE_ID_BYTES)
      end

      def new_span_id
        SecureRandom.hex(SPAN_ID_BYTES)
      end

      def zero?(id)
        ZERO_ID.match?(id)
      end
    end
  end
end
