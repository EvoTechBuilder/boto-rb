# frozen_string_literal: true

module Boto
  module Telemetry
    # The monitor of one project in one process: counts each request into its series, keeps the traces the sampler
    # asks for, groups the errors and hands the batches to a delivery. The plugin builds it at start, after the fork.
    class Agent
      METHOD_KEY = "REQUEST_METHOD"
      PATH_KEY = "PATH_INFO"
      ROUTE_KEY = "boto.route"
      ERROR_KEY = "boto.error"
      TRACE_KEY = "boto.trace"
      TRACEPARENT_KEY = "HTTP_TRACEPARENT"
      INTERNAL_ERROR = 500

      # outbound is the HTTP policy of the project (see HttpSpans); nil means the outgoing calls are not traced.
      def initialize(service:, routes:, sampler:, delivery:, project_dir:, boto_version:, pool:, outbound: nil)
        @service = service
        @sampler = sampler
        @delivery = delivery
        @outbound = outbound
        @collector = Collector.new(routes:)
        @errors = Errors.new(project_dir:, clock: Batch::WALL_CLOCK)
        @traces = TraceBuffer.new
        @batch = Batch.new(service:, process: Process.pid, boto_version:, started_at: Time.now,
                           collector: @collector, traces: @traces, errors: @errors, runtime: Runtime.new(pool:))
        @built = false
        @skip_last_batch = false
      end

      def start
        OperationTracing.install
        OperationTracing.register(@service, self)
        SqlSpans.retain
        HttpSpans.install if @outbound
        @delivery.start { build_batch }
      end

      # Sends the last batch, then lets go of the process-wide hooks. The supervisor of --processes starts the app
      # to check the boot and stops it before forking: that process never served, so it sends nothing, or the panel
      # would count it as one more worker.
      def stop
        @skip_last_batch = !@built && !@collector.recorded?
        @delivery.stop
        SqlSpans.release
        OperationTracing.unregister(@service, self)
      end

      # Hands the current batch over now. Only the local deliveries have it (development and transports).
      def flush = @delivery.flush

      def record_operation(name, outcome, seconds)
        @collector.record_operation(name, outcome, seconds)
      end

      # Runs the rest of the app for one request and records it. The request's trace is left in env[TRACE_KEY]
      # when the sampler drew it at the start, so the request log can quote its ids.
      def request(env, app)
        @collector.request_started
        trace = start_trace(env)
        previous = Current.set(trace)
        started = Current::CLOCK.call
        response = app.call(env)
      rescue StandardError => failure
        raise
      ensure
        finish(env, response, failure, trace, started)
        Current.set(previous)
        @collector.request_finished
      end

      private

      def build_batch
        return if @skip_last_batch

        @built = true
        @batch.build
      end

      # Counts the request, and keeps its trace when the sampler says so. An error or a slow request gets a trace
      # here even when it was not drawn at the start, with the request span only.
      def finish(env, response, failure, trace, started)
        duration = Current::CLOCK.call - started
        status = response ? response[0] : INTERNAL_ERROR
        error = failure || env[ERROR_KEY]
        route = env[ROUTE_KEY]
        @collector.record_request(env[METHOD_KEY], route, status, duration)
        reason = @sampler.keep?(status:, duration:, error: !error.nil?, sampled: !trace.nil?,
                                parent_sampled: trace&.parent_sampled || false)
        return unless reason

        trace ||= new_trace(env, Time.now - duration)
        @errors.record(error, verb: env[METHOD_KEY], route:, trace_id: trace.trace_id) if error
        trace.finish(route:, status:, duration:, reason:)
        @traces.push(trace.to_h)
      end

      def start_trace(env)
        context = TraceContext.parse(env[TRACEPARENT_KEY])
        return nil unless @sampler.start_trace?(parent_sampled: context&.last || false)

        env[TRACE_KEY] = new_trace(env, Time.now, context)
      end

      # A caller that sampled its request asks for this one to be kept too, so the chain of services stays whole; the
      # header is parsed once, at the start, and the trace keeps the flag for the end of the request.
      def new_trace(env, started_at, context = TraceContext.parse(env[TRACEPARENT_KEY]))
        trace_id, parent_id, parent_sampled = context || [TraceContext.new_trace_id, nil, false]
        Trace.new(trace_id:, parent_id:, verb: env[METHOD_KEY], path: env[PATH_KEY],
                  started_at:, clock: Current::CLOCK, outbound: @outbound, parent_sampled:)
      end
    end
  end
end
