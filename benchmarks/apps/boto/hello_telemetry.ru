# frozen_string_literal: true

require "boto"
require "boto/telemetry"

# hello com o plugin :telemetry, sem log e sem exportador (sem OTEL_EXPORTER_OTLP_ENDPOINT): mede o custo do span.
module BenchHelloTelemetry
  class Root < Boto::Endpoint
    get "/"
    def call = { hello: "world" }
  end

  CONFIGURATION = Boto::Configuration.new(env_name: "production")
  CONFIGURATION.use(:telemetry, log: false)
end

run Boto::App.new(namespace: BenchHelloTelemetry, plugins: BenchHelloTelemetry::CONFIGURATION.plugins,
                  env_name: "production", error_output: $stderr)
