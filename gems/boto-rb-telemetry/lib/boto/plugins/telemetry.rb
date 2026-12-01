# frozen_string_literal: true

module Boto
  module Plugins
    # The monitor agent of the project: counts each request into series, keeps the traces the sampler asks for, and
    # ships the batches to the gateway (BOTO_MONITOR_URL, or the gateway of the same process in development). With
    # log: true it also writes one JSON line per request. With nowhere to ship and no log, requests go straight through.
    class Telemetry < Boto::Plugin
      scope :global

      include Boto::Telemetry::Options

      DEFAULT_SAMPLE = 0.05
      DEFAULT_SLOW = 0.5
      REMOVED_OPTIONS = %i[instrument metrics span_processor metric_reader].freeze
      QUERY_KEY = "QUERY_STRING"
      STATUS_INDEX = 0
      AGENT = Boto::Telemetry::Agent

      # The running agent, nil without a delivery. Tests flush the batches through it.
      attr_reader :agent

      def attach(app)
        @routes = app.endpoints.map { |endpoint| app.route_for(endpoint) }
        @title = app.title
      end

      def call(env, app)
        return app.call(env) unless @recording

        started = monotonic_now
        response = @agent ? @agent.request(env, app) : app.call(env)
        write_log(env, response[STATUS_INDEX], started) if @log
        response
      end

      def start
        return if @started

        @started = true
        @agent = build_agent
        @recording = @log || !@agent.nil?
        @agent&.start
      end

      # Safe to call twice: the second call finds the agent already stopped.
      def stop
        return unless @started

        @started = false
        @recording = false
        @agent&.stop
        @agent = nil
      end

      # Called by the app for each plugin of its chains: the plugins inside this one get a span per request.
      def wrap_plugin(plugin, app) = Boto::Telemetry::PluginSpans.wrap(plugin, app)

      private

      # transport: and output: are for tests and the benchmark. transport receives each batch (a Hash) instead of the
      # gateway; output receives the request log lines.
      def configure(filter: [], log: true, sample: DEFAULT_SAMPLE, slow: DEFAULT_SLOW, http: true, propagate: :all,
                    n_plus_one: Boto::Telemetry::NPlusOnes::DEFAULT_THRESHOLD, transport: nil, output: $stdout,
                    **options)
        reject_options(options)
        @log = boolean(:log, log)
        @n_plus_one = threshold(:n_plus_one, n_plus_one)
        @outbound = outbound_policy(http, propagate)
        @output = output
        masking = Boto::Telemetry::Filter.new(extra: list(:filter, filter))
        @request_log = Boto::Telemetry::RequestLog.new(filter: masking)
        @sampler = Boto::Telemetry::Sampler.new(sample:, slow:, all: development?)
        @destination = Boto::Telemetry::Destination.new(env:, env_name:, transport:)
        @project = File.basename(project_dir.to_s)
        @routes = []
        @title = nil
        @started = false
        @recording = false
      end

      # nil when http is off: the agent then leaves the outgoing calls alone.
      def outbound_policy(http, propagate)
        policy = propagation(:propagate, propagate)
        boolean(:http, http) ? policy : nil
      end

      def reject_options(options)
        options.each_key { |name| raise ArgumentError, unknown_option_message(name) }
      end

      def unknown_option_message(name)
        return "telemetry: unknown option #{name}" unless REMOVED_OPTIONS.include?(name)

        "telemetry: #{name} was removed in 0.27; the monitor is now built in (see the CHANGELOG)"
      end

      def build_agent
        delivery = @destination.build
        return nil unless delivery

        # Without a project dir (a benchmark, a bare console) the errors are grouped against the working directory.
        AGENT.new(
          service: @project, routes: @routes, sampler: @sampler, delivery:, project_dir: project_dir.to_s,
          boto_version: Boto::VERSION, pool: Boto::Telemetry::DatabasePool.new(@title), outbound: @outbound,
          n_plus_one: @n_plus_one
        )
      end

      def write_log(env, status, started)
        trace = env[AGENT::TRACE_KEY]
        @output.write(@request_log.line(
                        project: @project, method: env[AGENT::METHOD_KEY], path: env[AGENT::PATH_KEY],
                        query: env[QUERY_KEY], route: env[AGENT::ROUTE_KEY], status: status,
                        duration: monotonic_now - started,
                        time: Process.clock_gettime(Process::CLOCK_REALTIME, :millisecond),
                        trace_id: trace&.trace_id, span_id: trace&.span_id
                      ))
        # A piped stdout (a container's) is buffered: without the flush the lines only show up at exit.
        @output.flush
      end

      def monotonic_now = Boto::Telemetry::Current::CLOCK.call
    end
  end
end
