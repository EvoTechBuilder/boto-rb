# frozen_string_literal: true

module Boto
  module Telemetry
    # The OTLP/HTTP exporter for the endpoint that the project's environment declares.
    module Otlp
      ENDPOINT = "OTEL_EXPORTER_OTLP_ENDPOINT"
      HEADERS = "OTEL_EXPORTER_OTLP_HEADERS"
      TRACES_PATH = "/v1/traces"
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

      # An explicit endpoint is used as it is, so the exporter does not add the signal path itself.
      def traces_url(endpoint)
        base = endpoint.delete_suffix("/")
        base.end_with?(TRACES_PATH) ? base : base + TRACES_PATH
      end
    end
  end
end
