# frozen_string_literal: true

require "securerandom"

module Boto
  module Telemetry
    module Tracing
      # Reads and writes the W3C `traceparent` header (version 00 only) and creates ids for new traces and spans.
      module TraceContext
        VERSION = "00"
        TRACE_ID_BYTES = 16
        SPAN_ID_BYTES = 8
        PATTERN = /\A#{VERSION}-(\h{32})-(\h{16})-(\h{2})\z/
        ZERO_ID = /\A0+\z/
        SAMPLED_FLAG = 0x01
        SAMPLED = "01"
        NOT_SAMPLED = "00"

        module_function

        # Returns [trace_id, parent_id, sampled] or nil when the header is missing or invalid.
        def parse(header)
          match = header && PATTERN.match(header)
          return nil unless match

          trace_id, parent_id, flags = match.captures
          return nil if zero?(trace_id) || zero?(parent_id)

          [trace_id, parent_id, flags.hex.anybits?(SAMPLED_FLAG)]
        end

        def format(trace_id, span_id, sampled)
          "#{VERSION}-#{trace_id}-#{span_id}-#{sampled ? SAMPLED : NOT_SAMPLED}"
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
end
