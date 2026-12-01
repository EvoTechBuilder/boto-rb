# frozen_string_literal: true

require "boto"
require "opentelemetry/sdk"
require "opentelemetry/exporter/otlp"
require "opentelemetry-metrics-sdk"
require "opentelemetry-exporter-otlp-metrics"
require "zeitwerk"

loader = Zeitwerk::Loader.for_gem_extension(Boto)
loader.setup

module Boto
  # OpenTelemetry traces, metrics and request logs for projects that enable the :telemetry plugin.
  module Telemetry
  end
end
