# frozen_string_literal: true

require "minitest/autorun"
require "boto/telemetry"

# The OpenTelemetry providers are process-wide, and a proxy accepts one delegate for good. Each test
# starts and ends with fresh proxies (no SDK), so a test that configures the SDK cannot leak into the next one.
module OtelGlobals
  module_function

  def reset
    OpenTelemetry.tracer_provider = OpenTelemetry::Internal::ProxyTracerProvider.new
    OpenTelemetry.meter_provider = OpenTelemetry::Internal::ProxyMeterProvider.new
    OpenTelemetry.propagation = OpenTelemetry::Context::Propagation::NoopTextMapPropagator.new
  end
end
