# frozen_string_literal: true

module Boto
  module Plugins
    # Traces each request with an OpenTelemetry span, writes one JSON log line per request and,
    # with metrics on, exports the process metrics through the same SDK.
    class Telemetry < Boto::Plugin
      scope :global

      include Boto::Telemetry::Options

      SERVICE_NAME = "OTEL_SERVICE_NAME"
      TRACER_NAME = "boto"
      METHOD_KEY = "REQUEST_METHOD"
      PATH_KEY = "PATH_INFO"
      QUERY_KEY = "QUERY_STRING"
      ROUTE_KEY = "boto.route"
      STATUS_INDEX = 0
      CLOCK = Process::CLOCK_MONOTONIC

      def call(env, app)
        return app.call(env) unless @recording

        started = monotonic_now
        span = @spans.start(env, @tracer) if @tracer
        response = measure(env) { span ? OpenTelemetry::Trace.with_span(span) { app.call(env) } : app.call(env) }
        @spans.record(span, env, response[STATUS_INDEX]) if span
        write_log(env, span, response[STATUS_INDEX], started) if @log
        response
      ensure
        span&.finish
      end

      def start
        return if @started

        sdk.start(Process.pid) { configure_sdk }
        exporting = sdk.configured?
        metrics = @metrics && exporting && sdk_meter_provider?
        Boto::Telemetry::OperationTracing.install(metrics: metrics, tracing: exporting)
        # Looked up once: the provider's #tracer takes a lock and builds a key on every call.
        @tracer = exporting ? OpenTelemetry.tracer_provider.tracer(TRACER_NAME) : nil
        @request_metrics = metrics ? Boto::Telemetry::RequestMetrics.new(project: project_name) : nil
        # Without an exporter and without the log there is nothing to record: requests go straight through.
        @recording = !@tracer.nil? || @log
        @started = true
      end

      # Safe to call twice: the SDK is shut down by the last plugin of the process that stops.
      def stop
        return unless @started

        @started = false
        sdk.stop(Process.pid) { OpenTelemetry.tracer_provider.shutdown }
      end

      private

      # span_processor: and metric_reader: are for tests only; they replace the OTLP exporters that the environment would build.
      def configure(filter: [], instrument: [], log: true, metrics: true, output: $stdout,
                    span_processor: nil, metric_reader: nil)
        @filter = Boto::Telemetry::Filter.new(extra: list(:filter, filter))
        @instrumentations = Boto::Telemetry::Instrumentation.prepare(list(:instrument, instrument))
        @log = boolean(:log, log)
        @metrics = boolean(:metrics, metrics)
        @output = output
        @span_processor = span_processor
        @metric_reader = metric_reader
        @spans = Boto::Telemetry::RequestSpan.new(filter: @filter, project: project_name)
        @request_log = Boto::Telemetry::RequestLog.new(filter: @filter)
        @project = project_name
        @started = false
        @recording = log
      end

      def configure_sdk
        processor = @span_processor || Boto::Telemetry::Otlp.span_processor(env)
        return false unless processor

        reader = metric_reader
        Boto::Telemetry::Aggregations.prefer(reader) if reader
        OpenTelemetry::SDK.configure do |config|
          config.service_name = env[SERVICE_NAME] || project_name
          config.resource = Boto::Telemetry::Instance.resource
          config.add_span_processor(processor)
          # Without a reader the SDK builds its own exporter from OTEL_METRICS_EXPORTER; a base reader never exports.
          config.add_metric_reader(reader || OpenTelemetry::SDK::Metrics::Export::MetricReader.new)
          @instrumentations.each { |name| config.use(name) }
        end
        # The SDK installs its meter provider even without a reader; without metrics the API's no-op one goes back in.
        OpenTelemetry.meter_provider = OpenTelemetry::Internal::ProxyMeterProvider.new unless reader
        true
      end

      # nil when metrics are off or there is no endpoint.
      def metric_reader
        return unless @metrics

        @metric_reader || Boto::Telemetry::Otlp.metric_reader(env)
      end

      # Without metrics the block runs as it is: no request is counted.
      def measure(env, &)
        return yield unless @request_metrics

        @request_metrics.track(env, &)
      end

      def write_log(env, span, status, started)
        context = @spans.valid_context(span)
        @output.write(@request_log.line(
                        project: @project, method: env[METHOD_KEY], path: env[PATH_KEY], query: env[QUERY_KEY],
                        route: env[ROUTE_KEY], status: status, duration: monotonic_now - started,
                        time: Process.clock_gettime(Process::CLOCK_REALTIME, :millisecond),
                        trace_id: context&.hex_trace_id, span_id: context&.hex_span_id
                      ))
        # A piped stdout (a container's) is buffered: without the flush the lines only show up at exit.
        @output.flush
      end

      def sdk_meter_provider? = OpenTelemetry.meter_provider.is_a?(OpenTelemetry::SDK::Metrics::MeterProvider)

      def sdk = Boto::Telemetry::Sdk::SHARED

      def project_name = File.basename(project_dir.to_s)

      def monotonic_now = Process.clock_gettime(CLOCK)
    end
  end
end
