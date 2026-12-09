# frozen_string_literal: true

require "boto"
require "boto/telemetry"

# hello com o plugin :telemetry, sem log e sem envio. O agente coleta as series, os traces e os erros de cada request;
# o transport descarta cada lote (a montagem do lote entra na medida, o envio nao). Mede o custo do agente por request.
# Sem acentos: o Rack le o .ru com o encoding do locale (US-ASCII sem LANG).
module BenchHelloTelemetry
  class Root < Boto::Endpoint
    get "/"
    def call = { hello: "world" }
  end

  # Env vazio: o benchmark nao le o BOTO_MONITOR_* do ambiente da maquina.
  CONFIGURATION = Boto::Configuration.new(env_name: "production", env: Boto::Env.new({}))
  CONFIGURATION.declare_plugin(:telemetry, log: false, transport: ->(_batch) {})
end

APP = Boto::App.new(namespace: BenchHelloTelemetry, plugins: BenchHelloTelemetry::CONFIGURATION.plugins,
                    env_name: "production", error_output: $stderr)
# O Falcon nao chama start: sem ele o agente nao comeca a coletar.
APP.start

run APP
