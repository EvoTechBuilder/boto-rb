# frozen_string_literal: true

require "boto"
require "boto/telemetry"

# hello com o plugin :telemetry, sem log e sem rede. O SDK e configurado com um SimpleSpanProcessor que descarta
# os spans (sincrono: o custo do span e do export entra no request) e um MetricReader base, que agrega as
# metricas em memoria e nunca exporta. Mede o custo de span e metricas por request, sem a exportacao.
# Sem acentos: o Rack le o .ru com o encoding do locale (US-ASCII sem LANG).
module BenchHelloTelemetry
  # Descarta cada span sem guarda-lo: nao acumula memoria entre os requests.
  class DiscardSpanExporter < OpenTelemetry::SDK::Trace::Export::SpanExporter
    def export(_span_data, timeout: nil) = OpenTelemetry::SDK::Trace::Export::SUCCESS
  end

  class Root < Boto::Endpoint
    get "/"
    def call = { hello: "world" }
  end

  SPAN_PROCESSOR = OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(DiscardSpanExporter.new)
  METRIC_READER = OpenTelemetry::SDK::Metrics::Export::MetricReader.new

  # Env vazio: o benchmark nao le o OTEL_* do ambiente da maquina.
  CONFIGURATION = Boto::Configuration.new(env_name: "production", env: Boto::Env.new({}))
  CONFIGURATION.use(:telemetry, log: false, span_processor: SPAN_PROCESSOR, metric_reader: METRIC_READER)
end

APP = Boto::App.new(namespace: BenchHelloTelemetry, plugins: BenchHelloTelemetry::CONFIGURATION.plugins,
                    env_name: "production", error_output: $stderr)
# O Falcon nao chama start: sem ele o SDK e as metricas nao sao configurados.
APP.start

run APP
