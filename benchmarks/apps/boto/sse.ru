# frozen_string_literal: true

require "boto"

# The sse scenario: GET /channels/:channel holds a stream that forwards what POST /publish/:channel publishes.
# Each event carries the wall clock of its publish, so the client measures the delivery latency.
module BenchSse
  extend Boto::ProjectApp::Namespace

  # Far above what the scenario opens: the benchmark measures the process, not the default limits.
  STREAMS = Boto::Configuration::Streams::DEFAULTS.with(max_connections: 20_000, max_per_client: 20_000)

  class Tick < Boto::Schema
    field :at, Float
  end

  class Listen < Boto::Endpoint
    get "/channels/:channel"
    param :channel, String
    events tick: Tick

    def call(channel:)
      updates = subscribe(channel)
      stream(updates) { |events| events.forward updates }
    end
  end

  class Publish < Boto::Endpoint
    post "/publish/:channel"
    param :channel, String

    def call(channel:)
      { subscribers: publish(channel, :tick, { at: Process.clock_gettime(Process::CLOCK_REALTIME) }) }
    end
  end
end

pub_sub = Boto::Plugins::PubSub.new(env_name: "production")
BenchSse.bind_app(Boto::ProjectContext.new(name: "bench_sse", env_name: "production", env: nil, plugins: [pub_sub],
                                           streams: BenchSse::STREAMS))
run Boto::App.new(namespace: BenchSse, plugins: [pub_sub], env_name: "production", error_output: $stderr,
                  streams: BenchSse::STREAMS)
