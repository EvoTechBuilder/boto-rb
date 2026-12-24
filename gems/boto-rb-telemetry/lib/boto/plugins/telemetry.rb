# frozen_string_literal: true

require "json"

module Boto
  module Plugins
    # The monitor agent of the project: counts each request into series, keeps the traces the sampler asks for, and
    # ships the batches to the gateway (BOTO_MONITOR_URL, or the gateway of the same process in development). With
    # log: true it also writes one JSON line per request. With nowhere to ship and no log, requests go straight through.
    # With browser: on, POST <base>_boto/rum takes the batches of the browsers (see Boto::Telemetry::Browser).
    class Telemetry < Boto::Plugin
      scope :global

      include Boto::Telemetry::Options

      DEFAULT_SAMPLE = 0.05
      DEFAULT_SLOW = 0.5
      REMOVED_OPTIONS = %i[instrument metrics span_processor metric_reader].freeze
      QUERY_KEY = "QUERY_STRING"
      STATUS_INDEX = 0
      AGENT = Boto::Telemetry::Agent
      RUM_PATH = "/_boto/rum"
      RUM_LIMIT = 60
      RUM_PERIOD = 60
      RUM_SCOPE = "rum"
      RATE_LIMIT_PLUGIN = :rate_limit
      OPERATIONS_FILE = %w[dist .boto operations.json].freeze

      # The running agent, nil without a delivery. Tests flush the batches through it.
      attr_reader :agent

      def attach(app)
        @app = app
        @routes = app.route_labels.map { |label| [label.verb, label.route, label.operation] }
        @title = app.title
        @rate_limit = rate_limit_of(app)
        @client_ip = app.client_ip if app.respond_to?(:client_ip)
        attach_stream_observer(app)
      end

      def call(env, app)
        return @rum.call(env) if @rum && env[AGENT::PATH_KEY] == RUM_PATH
        return app.call(env) unless @recording

        started = monotonic_now
        response = @agent ? @agent.request(env, app) : app.call(env)
        write_log(env, response[STATUS_INDEX], started) if @log
        response
      end

      def start
        return if @started

        @started = true
        @jobs = job_monitor_of(@app)
        @agent = build_agent
        @recording = @log || !@agent.nil?
        @rum = build_receiver
        @agent&.start
      end

      # Safe to call twice: the second call finds the agent already stopped.
      def stop
        return unless @started

        @started = false
        @recording = false
        @rum = nil
        @agent&.stop
        @agent = nil
      end

      # Called by the app for each plugin of its chains: the plugins inside this one get a span per request.
      def wrap_plugin(plugin, app) = Boto::Telemetry::Instrumentation::PluginSpans.wrap(plugin, app)

      # The <meta> the spa reads for the browser side, as JSON; nil when browser: is off. base is the URL prefix the
      # browser sees ("/" for the spa at the root).
      def browser_meta(base:)
        return nil unless @browser

        JSON.generate(endpoint: "#{base}_boto/rum", sample: @browser[:sample], traceSample: @browser[:trace_sample])
      end

      private

      # transport: and output: are for tests and the benchmark. transport receives each batch (a Hash) instead of the
      # gateway; output receives the request log lines.
      def configure(filter: [], log: true, sample: DEFAULT_SAMPLE, slow: DEFAULT_SLOW, http: true, propagate: :all,
                    n_plus_one: Boto::Telemetry::Instrumentation::NPlusOnes::DEFAULT_THRESHOLD,
                    transport: nil, output: $stdout, browser: nil, **options)
        reject_options(options)
        @log = boolean(:log, log)
        @n_plus_one = threshold(:n_plus_one, n_plus_one)
        @outbound = outbound_policy(http, propagate)
        @output = output
        @filter = Boto::Telemetry::Filter.new(extra: list(:filter, filter))
        @request_log = Boto::Telemetry::RequestLog.new(filter: @filter)
        @sampler = Boto::Telemetry::Tracing::Sampler.new(sample:, slow:, all: development?)
        @destination = Boto::Telemetry::Delivery::Destination.new(env:, env_name:, transport:)
        @project = File.basename(project_dir.to_s)
        @browser = browser_settings(browser, development: development?)
        @operations = @browser ? Boto::Telemetry::Browser::Operations.read(operations_path) : nil
        @routes = []
        @title = nil
        @rate_limit = nil
        @rum = nil
        @streams = nil
        @jobs = nil
        @app = nil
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

        @jobs&.watch(interval: delivery.interval, mask: @filter)
        # Without a project dir (a benchmark, a bare console) the errors are grouped against the working directory.
        AGENT.new(
          service: @project, routes: @routes, sampler: @sampler, delivery:, project_dir: project_dir.to_s,
          boto_version: Boto::VERSION, pool: Boto::Telemetry::Metrics::DatabasePool.new(@title), outbound: @outbound,
          n_plus_one: @n_plus_one, browser_routes: @browser&.fetch(:routes), streams: @streams, jobs: @jobs
        )
      end

      # The :jobs plugin of the app, found by duck typing (job_monitor). Looked up at start: the plugins are all
      # attached by then, whatever the order they were declared in.
      def job_monitor_of(app)
        return nil unless app.respond_to?(:plugins)

        app.plugins.find { it.respond_to?(:job_monitor) }&.job_monitor
      end

      # The app calls the observer on each stream it opens; the series ride in this worker's batches.
      def attach_stream_observer(app)
        return unless app.respond_to?(:stream_observer=)

        @streams = Boto::Telemetry::Metrics::Streams.new
        app.stream_observer = @streams
      end

      # Only with an agent to ship to: without a monitor the browser has nowhere to go, so the path is not served.
      def build_receiver
        return nil unless @agent&.browser

        Boto::Telemetry::Browser::Receiver.new(
          collector: @agent.browser, operations: @operations, filter: @filter, limiter: rum_limiter,
          client_ip: rum_client_ip
        )
      end

      # The app's client IP rule (the :rate_limit's own trusted_proxies, else app.trusted_proxies), so X-Forwarded-For
      # counts only from the proxies the project trusts. Without an app, the private networks are trusted: an ingress
      # inside the network forwards the visitor, and a visitor that reaches the server straight from outside cannot
      # pick its IP.
      def rum_client_ip
        @client_ip || Boto::ClientIp.new(trusted_proxies: Boto::ClientIp::PRIVATE_NETWORKS)
      end

      # The store of the project's :rate_limit when there is one, so the counts sit with the others; else in memory.
      def rum_limiter
        return @rate_limit.endpoint_limiter(limit: RUM_LIMIT, period: RUM_PERIOD, scope: RUM_SCOPE) if @rate_limit

        Boto::Telemetry::Browser::RateWindow.new(limit: RUM_LIMIT, period: RUM_PERIOD)
      end

      def rate_limit_of(app)
        return nil unless app.respond_to?(:plugins)

        app.plugins.find { |plugin| plugin.class.plugin_name == RATE_LIMIT_PLUGIN }
      end

      def operations_path
        project_dir && File.join(project_dir.to_s, *OPERATIONS_FILE)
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

      def monotonic_now = Boto::Telemetry::Tracing::Current::CLOCK.call
    end
  end
end
