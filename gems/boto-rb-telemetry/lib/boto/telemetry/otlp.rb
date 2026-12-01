# frozen_string_literal: true

module Boto
  module Telemetry
    # The OTLP/HTTP exporters for the endpoint that the project's environment declares.
    module Otlp
      ENDPOINT = "OTEL_EXPORTER_OTLP_ENDPOINT"
      HEADERS = "OTEL_EXPORTER_OTLP_HEADERS"
      INTERVAL = "OTEL_METRIC_EXPORT_INTERVAL"
      TRACES_PATH = "/v1/traces"
      METRICS_PATH = "/v1/metrics"
      DEFAULT_INTERVAL = "60000"
      NO_HEADERS = {}.freeze

      module_function

      # nil without an endpoint: the SDK then stays unconfigured and no connection is opened.
      def span_processor(env)
        endpoint = env[ENDPOINT]
        return if endpoint.to_s.empty?

        exporter = OpenTelemetry::Exporter::OTLP::Exporter.new(
          endpoint: traces_url(endpoint), headers: env[HEADERS] || NO_HEADERS
        )
        OpenTelemetry::SDK::Trace::Export::BatchSpanProcessor.new(exporter)
      end

      # nil without an endpoint, as span_processor. The reader exports on its own thread, every interval.
      def metric_reader(env)
        endpoint = env[ENDPOINT]
        return if endpoint.to_s.empty?

        exporter = OpenTelemetry::Exporter::OTLP::Metrics::MetricsExporter.new(
          endpoint: metrics_url(endpoint), headers: env[HEADERS] || NO_HEADERS
        )
        OpenTelemetry::SDK::Metrics::Export::PeriodicMetricReader.new(
          exporter: exporter, export_interval_millis: export_interval(env)
        )
      end

      def traces_url(endpoint) = signal_url(endpoint, TRACES_PATH)

      def metrics_url(endpoint) = signal_url(endpoint, METRICS_PATH)

      # An explicit endpoint is used as it is, so the exporter does not add the signal path itself.
      def signal_url(endpoint, path)
        base = endpoint.delete_suffix("/")
        base.end_with?(path) ? base : base + path
      end

      def export_interval(env)
        value = env.fetch(INTERVAL, DEFAULT_INTERVAL)
        millis = Integer(value, exception: false)
        return millis if millis&.positive?

        raise ArgumentError, "#{INTERVAL} must be a positive integer of milliseconds, got #{value.inspect}"
      end
    end
  end
end
