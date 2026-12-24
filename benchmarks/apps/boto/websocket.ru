# frozen_string_literal: true

require "boto"

# The websocket scenario: GET /live/:channel holds a socket that echoes what the client sends and relays what
# POST /publish/:channel publishes. Each message carries the wall clock of its send, so the client measures latency.
module BenchWebsocket
  extend Boto::ProjectApp::Namespace

  # Far above what the scenario opens: the benchmark measures the process, not the default limits.
  STREAMS = Boto::Configuration::Streams::DEFAULTS.with(max_connections: 20_000, max_per_client: 20_000)
  # The echo rounds send as fast as the reactor answers: the default 50 messages per second would slow them down.
  SOCKETS = Boto::Configuration::Sockets::DEFAULTS.with(messages_per_second: 1_000_000)

  class Stamp < Boto::Schema
    field :at, Float
  end

  class Live < Boto::Endpoint
    get "/live/:channel"
    param :channel, String
    socket receives: { message: Stamp }, sends: { message: Stamp }

    def call(channel:)
      room = subscribe(channel)
      connect(room) do |socket|
        socket.relay room
        socket.each { |message| socket.emit(:message, message.data) }
      end
    end
  end

  class Publish < Boto::Endpoint
    post "/publish/:channel"
    param :channel, String

    def call(channel:)
      { subscribers: publish(channel, :message, { at: Process.clock_gettime(Process::CLOCK_REALTIME) }) }
    end
  end
end

pub_sub = Boto::Plugins::PubSub.new(env_name: "production")
BenchWebsocket.bind_app(Boto::ProjectContext.new(name: "bench_websocket", env_name: "production", env: nil,
                                                 plugins: [pub_sub], streams: BenchWebsocket::STREAMS))
run Boto::App.new(namespace: BenchWebsocket, plugins: [pub_sub], env_name: "production", error_output: $stderr,
                  streams: BenchWebsocket::STREAMS, sockets: BenchWebsocket::SOCKETS)
