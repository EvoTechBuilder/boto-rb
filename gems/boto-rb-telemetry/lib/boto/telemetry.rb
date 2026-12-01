# frozen_string_literal: true

require "boto"
require "opentelemetry/sdk"
require "opentelemetry/exporter/otlp"
require "zeitwerk"

loader = Zeitwerk::Loader.for_gem_extension(Boto)
loader.setup

module Boto
  # OpenTelemetry traces and request logs for projects that enable the :telemetry plugin.
  module Telemetry
  end
end
