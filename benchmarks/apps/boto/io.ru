# frozen_string_literal: true

require "boto"

module BenchIo
  WAIT_SECONDS = 0.02

  class Root < Boto::Endpoint
    get "/"

    def call
      sleep WAIT_SECONDS
      sleep WAIT_SECONDS
      { hello: "world" }
    end
  end
end

run Boto::App.new(namespace: BenchIo, env_name: "production", error_output: $stderr)
