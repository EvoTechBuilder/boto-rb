# frozen_string_literal: true

# Loads the repository bundle, so a plain `rake test` never picks an installed boto-rb gem.
require "bundler/setup"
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

# Keeps the metrics for a test to read, and counts the shutdowns that the SDK sends.
class MetricsSink < OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter
  attr_reader :shutdowns

  def initialize
    super
    @shutdowns = 0
  end

  def shutdown(timeout: nil)
    @shutdowns += 1
    super()
  end

  # Pulls the reader and returns the data points of the named metric (the latest cumulative ones).
  def points(name)
    pull
    snapshot = metric_snapshots.select { |metric| metric.name == name }.last
    snapshot ? snapshot.data_points : []
  end
end
