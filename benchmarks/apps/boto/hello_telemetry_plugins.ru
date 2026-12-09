# frozen_string_literal: true

require "boto"
require "boto/telemetry"

# hello_telemetry com dois plugins depois do :telemetry (um global e um de endpoint), que so repassam o request.
# Mede o custo do embrulho de cada plugin (wrap_plugin): sem trace, o plugin roda direto; com amostra padrao, so uma
# fracao dos requests grava spans. Sem acentos: o Rack le o .ru com o encoding do locale (US-ASCII sem LANG).
module BenchHelloTelemetryPlugins
  class PassGlobal < Boto::Plugin
    scope :global
    def call(env, app) = app.call(env)
  end

  class PassEndpoint < Boto::Plugin
    def call(env, app) = app.call(env)
  end

  class Root < Boto::Endpoint
    get "/"
    def call = { hello: "world" }
  end

  CONFIGURATION = Boto::Configuration.new(env_name: "production", env: Boto::Env.new({}))
  CONFIGURATION.declare_plugin(:telemetry, log: false, transport: ->(_batch) {})
end

PLUGINS = BenchHelloTelemetryPlugins::CONFIGURATION.plugins + [
  BenchHelloTelemetryPlugins::PassGlobal.new(env_name: "production"),
  BenchHelloTelemetryPlugins::PassEndpoint.new(env_name: "production")
]
APP = Boto::App.new(namespace: BenchHelloTelemetryPlugins, plugins: PLUGINS, env_name: "production",
                    error_output: $stderr)
APP.start

run APP
