# frozen_string_literal: true

module Boto
  module Plugins
    # Traces each request with an OpenTelemetry span and writes one JSON log line per request.
    class Telemetry < Boto::Plugin
      scope :global

      SERVICE_NAME = "OTEL_SERVICE_NAME"
      TRACER_NAME = "boto"
      METHOD_KEY = "REQUEST_METHOD"
      PATH_KEY = "PATH_INFO"
      QUERY_KEY = "QUERY_STRING"
      ROUTE_KEY = "boto.route"
      STATUS_INDEX = 0
      CLOCK = Process::CLOCK_MONOTONIC

      def call(env, app)
        started = monotonic_now
        span = @spans.start(env, tracer)
        response = OpenTelemetry::Trace.with_span(span) { app.call(env) }
        @spans.record(span, env, response[STATUS_INDEX])
        write_log(env, span, response[STATUS_INDEX], started) if @log
        response
      ensure
        span&.finish
      end

      def start
        return if @started

        sdk.start(Process.pid) { configure_sdk }
        Boto::Telemetry::OperationTracing.install
        @started = true
      end

      # Safe to call twice: the SDK is shut down by the last plugin of the process that stops.
      def stop
        return unless @started

        @started = false
        sdk.stop(Process.pid) { OpenTelemetry.tracer_provider.shutdown }
      end

      private

      # span_processor: is for tests only; it replaces the OTLP exporter that the environment would build.
      def configure(filter: [], instrument: [], log: true, output: $stdout, span_processor: nil)
        @filter = Boto::Telemetry::Filter.new(extra: list(:filter, filter))
        @instrumentations = Boto::Telemetry::Instrumentation.prepare(list(:instrument, instrument))
        @log = boolean(:log, log)
        @output = output
        @span_processor = span_processor
        @spans = Boto::Telemetry::RequestSpan.new(filter: @filter, project: project_name)
        @request_log = Boto::Telemetry::RequestLog.new(filter: @filter)
        @started = false
      end

      def configure_sdk
        processor = @span_processor || Boto::Telemetry::Otlp.span_processor(env)
        return false unless processor

        OpenTelemetry::SDK.configure do |config|
          config.service_name = env[SERVICE_NAME] || project_name
          config.add_span_processor(processor)
          @instrumentations.each { |name| config.use(name) }
        end
        true
      end

      def write_log(env, span, status, started)
        @output.puts(@request_log.line(
                       project: project_name, method: env[METHOD_KEY], path: env[PATH_KEY], query: env[QUERY_KEY],
                       route: env[ROUTE_KEY], status: status, duration: monotonic_now - started,
                       time: Time.now.utc, **@spans.ids(span)
                     ))
        # A piped stdout (a container's) is buffered: without the flush the lines only show up at exit.
        @output.flush
      end

      def tracer = OpenTelemetry.tracer_provider.tracer(TRACER_NAME)

      def sdk = Boto::Telemetry::Sdk::SHARED

      def project_name = File.basename(project_dir.to_s)

      def monotonic_now = Process.clock_gettime(CLOCK)

      def list(name, value)
        return value if value.is_a?(Array)

        raise ArgumentError, "telemetry: #{name} must be an Array, got #{value.inspect}"
      end

      def boolean(name, value)
        return value if [true, false].include?(value)

        raise ArgumentError, "telemetry: #{name} must be true or false, got #{value.inspect}"
      end
    end
  end
end
