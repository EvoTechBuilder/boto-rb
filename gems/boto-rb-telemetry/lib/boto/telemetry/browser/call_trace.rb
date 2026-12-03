# frozen_string_literal: true

require "time"

module Boto
  module Telemetry
    module Browser
      # The trace of one sampled browser call, in the trace format of the batch: a `browser` span for the page and a
      # `fetch` span whose id is the span of the traceparent the client sent. The service's trace has that id as its
      # parent, so the gateway nests it under the fetch.
      module CallTrace
        MS = 1000.0
        REASON = Tracing::Sampler::REASON_SAMPLE
        BROWSER_KIND = "browser"
        FETCH_KIND = "fetch"
        ROOT_START = 0.0

        module_function

        def build(call, route)
          duration = call.ms / MS
          {
            trace_id: call.trace.id, parent_id: nil, verb: nil, route:, path: route, status: call.status,
            started_at: Time.at(call.trace.start / MS).getutc.iso8601, duration:, reason: REASON,
            spans: [span(BROWSER_KIND, route, duration, nil), span(FETCH_KIND, "#{call.ref}.#{call.op}", duration, call.trace.span)]
          }
        end

        def span(kind, name, duration, id)
          Tracing::Span.new(kind:, name:, start: ROOT_START, duration:, id:).to_h
        end
      end
    end
  end
end
