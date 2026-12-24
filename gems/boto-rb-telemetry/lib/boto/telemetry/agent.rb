# frozen_string_literal: true

module Boto
  module Telemetry
    # The monitor of one project in one process: counts each request into its series, keeps the traces the sampler
    # asks for, groups the errors and hands the batches to a delivery. The plugin builds it at start, after the fork.
    class Agent
      # nil unless the project has browser: on. The RUM receiver records into it.
      attr_reader :browser

      METHOD_KEY = "REQUEST_METHOD"
      PATH_KEY = "PATH_INFO"
      ROUTE_KEY = "boto.route"
      ERROR_KEY = "boto.error"
      TRACE_KEY = "boto.trace"
      TRACEPARENT_KEY = "HTTP_TRACEPARENT"
      INTERNAL_ERROR = 500
      N_PLUS_ONE_REASON = "n_plus_one"

      # outbound is the HTTP policy of the project (see Instrumentation::HttpSpans); nil means the outgoing calls
      # are not traced.
      # n_plus_one is the repeats of one statement that make a request an N+1 (false turns the count off).
      # browser_routes is the route limit of the browser series; nil leaves the browser side off (see Browser::Collector).
      # streams is the stream observer of the app (Metrics::Streams); nil leaves the streams key out of the batch.
      # jobs is the job monitor of the process (Boto::Jobs::Monitor), nil when the process runs no jobs.
      def initialize(service:, routes:, sampler:, delivery:, project_dir:, boto_version:, pool:, outbound: nil,
                     n_plus_one: Instrumentation::NPlusOnes::DEFAULT_THRESHOLD, browser_routes: nil, streams: nil,
                     jobs: nil)
        @service = service
        @jobs = jobs
        @sampler = sampler
        @delivery = delivery
        @outbound = outbound
        @n_plus_one = n_plus_one
        @collector = Metrics::Collector.new(routes:)
        @errors = Metrics::Errors.new(project_dir:, clock: Delivery::Batch::WALL_CLOCK)
        streams.errors = @errors if streams
        @n_plus_ones = Instrumentation::NPlusOnes.new(clock: Delivery::Batch::WALL_CLOCK)
        @traces = Tracing::TraceBuffer.new
        @browser = Browser::Collector.new(routes: browser_routes, traces: @traces) if browser_routes
        @batch = Delivery::Batch.new(service:, process: Process.pid, boto_version:, started_at: Time.now,
                                     collector: @collector, traces: @traces, errors: @errors, n_plus_ones: @n_plus_ones,
                                     runtime: Metrics::Runtime.new(pool:), browser: @browser, streams:, jobs:)
        @built = false
        @skip_last_batch = false
      end

      def start
        Instrumentation::OperationTracing.install
        Instrumentation::OperationTracing.register(@service, self)
        Instrumentation::SqlSpans.retain
        Instrumentation::HttpSpans.install if @outbound
        @delivery.start(on_actions: method(:perform_actions)) { build_batch }
      end

      # Sends the last batch, then lets go of the process-wide hooks. The supervisor of --processes starts the app
      # to check the boot and stops it before forking: that process never served, so it sends nothing, or the panel
      # would count it as one more worker.
      def stop
        # A process whose jobs counted something still sends them: its run ends with no request at all.
        @skip_last_batch = !@built && !@collector.recorded? && !jobs_pending?
        @delivery.stop
        Instrumentation::SqlSpans.release
        Instrumentation::OperationTracing.unregister(@service, self)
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
        previous = Tracing::Current.set(trace)
        counting = Instrumentation::QueryCounter.start(env) if @n_plus_one
        started = Tracing::Current::CLOCK.call
        response = app.call(env)
      rescue StandardError => failure
        raise
      ensure
        queries = Instrumentation::QueryCounter.finish(env, counting) if @n_plus_one
        finish(env, response, failure, trace, started, queries)
        Tracing::Current.set(previous)
        @collector.request_finished
      end

      private

      def jobs_pending? = @jobs ? @jobs.pending? : false

      # The panel's actions (the "actions" list of a reply) go to the jobs; the telemetry does not read them.
      def perform_actions(actions) = @jobs&.perform(actions)

      def build_batch
        return if @skip_last_batch

        @built = true
        @batch.build
      end

      # Counts the request, and keeps its trace when the sampler says so. An error or a slow request gets a trace
      # here even when it was not drawn at the start, with the request span only.
      def finish(env, response, failure, trace, started, queries)
        duration = Tracing::Current::CLOCK.call - started
        status = response ? response[0] : INTERNAL_ERROR
        error = failure || env[ERROR_KEY]
        route = env[ROUTE_KEY]
        @collector.record_request(env[METHOD_KEY], route, status, duration)
        repeated = repeated?(queries)
        reason = reason_for(trace, status:, duration:, error:, repeated:)
        return unless reason

        trace ||= new_trace(env, Time.now - duration)
        @errors.record(error, verb: env[METHOD_KEY], route:, trace_id: trace.trace_id) if error
        record_n_plus_ones(env, queries, trace.trace_id) if repeated
        trace.finish(route:, status:, duration:, reason:)
        @traces.push(trace.to_h)
      end

      # The sampler's reason wins, except a plain sample: a request with an N+1 is kept as one, so its trace says why.
      def reason_for(trace, status:, duration:, error:, repeated:)
        reason = @sampler.keep?(status:, duration:, error: !error.nil?, sampled: !trace.nil?,
                                parent_sampled: trace&.parent_sampled || false)
        return reason unless repeated && (reason.nil? || reason == Tracing::Sampler::REASON_SAMPLE)

        N_PLUS_ONE_REASON
      end

      def repeated?(queries)
        return false unless queries

        queries.each_value.any? { |count| count >= @n_plus_one }
      end

      def record_n_plus_ones(env, queries, trace_id)
        queries.each do |shape, count|
          next if count < @n_plus_one

          @n_plus_ones.record(verb: env[METHOD_KEY], route: env[ROUTE_KEY], sql: shape, repeats: count, trace_id:)
        end
      end

      def start_trace(env)
        context = Tracing::TraceContext.parse(env[TRACEPARENT_KEY])
        return nil unless @sampler.start_trace?(parent_sampled: context&.last || false)

        env[TRACE_KEY] = new_trace(env, Time.now, context)
      end

      # A caller that sampled its request asks for this one to be kept too, so the chain of services stays whole; the
      # header is parsed once, at the start, and the trace keeps the flag for the end of the request.
      def new_trace(env, started_at, context = Tracing::TraceContext.parse(env[TRACEPARENT_KEY]))
        trace_id, parent_id, parent_sampled = context || [Tracing::TraceContext.new_trace_id, nil, false]
        Tracing::Trace.new(trace_id:, parent_id:, verb: env[METHOD_KEY], path: env[PATH_KEY],
                           started_at:, clock: Tracing::Current::CLOCK, outbound: @outbound, parent_sampled:)
      end
    end
  end
end
