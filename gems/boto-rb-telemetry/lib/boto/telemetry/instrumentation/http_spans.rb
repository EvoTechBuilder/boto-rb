# frozen_string_literal: true

require "net/http"

module Boto
  module Telemetry
    module Instrumentation
      # Records the outgoing HTTP calls made while a traced request runs as "http" spans, and sends the traceparent to
      # the hosts the project's propagate: policy allows, so the trace of the called service hangs under the span.
      # Prepended once per process; a call without a trace (or whose project turned http off) runs the original method.
      module HttpSpans
        KIND = "http"
        TRACEPARENT = "traceparent"
        ALL = :all
        NONE = :none

        # Net::HTTP#request calls start and then itself again when the connection is closed, so the inner call (the
        # one that is started) is the one that records, and the outer one only passes through.
        module NetHttp
          def request(req, body = nil, &block)
            trace = Tracing::Current.trace
            return super unless trace&.outbound && started?

            authority = "#{address}:#{port}"
            HttpSpans.record(trace, verb: req.method, authority:, path: req.path, status: :code) do |span_id|
              HttpSpans.propagate(trace, req, authority, span_id)
              super(req, body, &block)
            end
          end
        end

        module AsyncHttp
          def call(request)
            trace = Tracing::Current.trace
            return super unless trace&.outbound

            # The client fills in its own authority only after this hook, so a path-only request still names its host.
            authority = request.authority || self.authority
            HttpSpans.record(trace, verb: request.method, authority:, path: request.path, status: :status) do |span_id|
              HttpSpans.propagate(trace, request.headers, authority, span_id)
              super(request)
            end
          end
        end

        module_function

        def install
          Net::HTTP.prepend(NetHttp)
          Async::HTTP::Client.prepend(AsyncHttp) if defined?(Async::HTTP::Client)
        end

        # Runs the call inside its span. The span id is created first, because it is the header's parent id.
        def record(trace, verb:, authority:, path:, status:)
          span_id = Tracing::TraceContext.new_span_id
          started = Tracing::Current::CLOCK.call
          response = nil
          begin
            response = yield span_id
          ensure
            code = response && response.public_send(status)
            finished = Tracing::Current::CLOCK.call
            trace.add_span(KIND, HttpName.call(verb:, authority:, path:, status: code), started, finished, id: span_id)
          end
          response
        end

        def propagate(trace, headers, authority, span_id)
          return unless propagate?(trace.outbound, HttpName.host(authority))

          headers[TRACEPARENT] = Tracing::TraceContext.format(trace.trace_id, span_id, true)
        end

        def propagate?(policy, host)
          case policy
          when ALL then true
          when NONE then false
          else policy.include?(host)
          end
        end
      end
    end
  end
end
