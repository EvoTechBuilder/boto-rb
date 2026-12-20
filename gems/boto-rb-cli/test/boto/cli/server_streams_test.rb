# frozen_string_literal: true

require "test_helper"
require "async"
require "async/http/internet"
require "socket"
require "stringio"
require "timeout"

# The endpoints of a real project: the server serves them the way `boto run` does.
module ServerStreamsShop
  extend Boto::ProjectApp::Namespace

  class Status < Boto::Schema
    field :state, String
  end

  # Subscribes before the stream opens, so it is refused by the store once the app drains.
  class Orders < Boto::Endpoint
    get "/orders"
    events status: Status

    def call
      updates = subscribe "orders"
      stream(updates) { |events| events.forward updates }
    end
  end

  # Opens no subscription, so during a drain only the stream registry refuses it.
  class Ticks < Boto::Endpoint
    get "/ticks"
    events status: Status

    def call = stream { |events| events.emit :status, { state: "ready" } }
  end
end

class Boto::CLI::ServerStreamsTest < Minitest::Test
  HOST = "127.0.0.1"
  ROUTE = "/events"
  STREAM_HEADERS = { "content-type" => "text/event-stream" }.freeze
  REFUSED = [503, { "content-type" => "text/plain" }, ["draining"]].freeze
  STREAM_DEADLINE_SECONDS = 60
  HEARTBEAT_SECONDS = 15
  SHORT_TIMEOUT = 0.5
  LONG_BLOCK_SECONDS = 5
  RUN_LIMIT_SECONDS = 10
  SETTLE = 0.05
  DRAIN_DELAY = 0.3
  GENEROUS_TIMEOUT = 2
  IO_TIMEOUT = 1
  SHORT_HEARTBEAT = 0.5
  # Past the io timeout: the stream is still open here, as the heartbeat writes keep it busy.
  STAYS_OPEN_SECONDS = 1.5

  Entry = Struct.new(:route, :events)

  # Serves SSE the way Boto::App does: the registry reserves a ticket, and the body is a Boto::Stream.
  class StreamApp
    attr_reader :streams

    def initialize(block, subscriptions: [], heartbeat: HEARTBEAT_SECONDS)
      @block = block
      @subscriptions = subscriptions
      @heartbeat = heartbeat
      @streams = Boto::Stream::Registry.new(max_connections: 10, max_per_client: 10)
    end

    def call(_env)
      ticket = @streams.reserve(ROUTE, "client")
      return REFUSED if ticket.is_a?(Symbol)

      [200, STREAM_HEADERS, stream_for(ticket)]
    end

    def drain! = @streams.drain!

    private

    def stream_for(ticket)
      Boto::Stream.new(
        entry: Entry.new(ROUTE, {}), block: @block, subscriptions: @subscriptions, ticket:, registry: @streams,
        writer_options: { heartbeat: @heartbeat, deadline: monotonic_now + STREAM_DEADLINE_SECONDS,
                          error_output: StringIO.new }
      )
    end

    def monotonic_now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def test_drain_closes_a_stream_in_forward_and_returns_before_the_timeout
    port = free_port
    subscription = Boto::PubSub::Subscription.new(channels: %w[news], queue_size: 8)
    server = server_for(port, StreamApp.new(->(events) { events.forward(subscription) }, subscriptions: [subscription]))
    outcome = {}
    started = monotonic_now

    run_server(server) do
      client = Async::Task.current.async { read_stream(port, outcome, ROUTE) }
      wait_for_status(outcome)
      outcome[:drained] = server.drain(delay: 0, timeout: GENEROUS_TIMEOUT)
      client.wait
    end

    assert outcome[:drained]
    assert_equal 200, outcome[:status]
    assert_operator monotonic_now - started, :<, SHORT_TIMEOUT
  end

  def test_drain_cuts_a_stream_that_outlasts_the_timeout
    port = free_port
    outcome = {}
    block = proc do |_events|
      sleep LONG_BLOCK_SECONDS
    ensure
      outcome[:block_ended] = true
    end
    server = server_for(port, StreamApp.new(block))
    started = monotonic_now

    run_server(server) do
      client = Async::Task.current.async { read_stream(port, outcome, ROUTE) }
      wait_for_status(outcome)
      outcome[:drained] = server.drain(delay: 0, timeout: SHORT_TIMEOUT)
      client.wait
    end

    refute outcome[:drained]
    assert outcome[:block_ended], "the cut must end the fiber running the block"
    assert_operator monotonic_now - started, :<, LONG_BLOCK_SECONDS
  end

  def test_io_timeout_keeps_a_stream_with_a_short_heartbeat_open
    port = free_port
    outcome = {}
    block = proc { |_events| sleep LONG_BLOCK_SECONDS }
    server = server_for(port, StreamApp.new(block, heartbeat: SHORT_HEARTBEAT), io_timeout: IO_TIMEOUT)

    run_server(server) do
      client = Async::Task.current.async { read_stream(port, outcome, ROUTE) }
      wait_for_status(outcome)
      sleep STAYS_OPEN_SECONDS
      outcome[:open_after_timeout] = !client.finished?
      server.drain(delay: 0, timeout: SHORT_TIMEOUT)
      client.wait
    end

    assert outcome[:open_after_timeout], "the io timeout must not cut a stream that writes its heartbeat"
  end

  def test_refuses_a_heartbeat_as_long_as_the_io_timeout
    app = StreamApp.new(->(_events) {})
    def app.stream_heartbeat = 30

    error = assert_raises(Boto::CLI::Error) { server_for(free_port, app, io_timeout: 30) }
    assert_match(/heartbeat \(30 s\).*IO timeout \(30 s\)/, error.message)
  end

  def test_stream_opened_during_the_drain_is_refused_by_the_app
    bind_store
    port = free_port
    server = server_for(port, build_app)
    opened = {}
    outcome = {}

    run_server(server) do
      client = Async::Task.current.async { read_stream(port, opened, "/orders") }
      wait_for_status(opened)
      drain = Async::Task.current.async { server.drain(delay: DRAIN_DELAY, timeout: SHORT_TIMEOUT) }
      sleep SETTLE
      read_stream(port, outcome, "/ticks")
      [drain, client].each(&:wait)
    end

    assert_equal 503, outcome[:status]
  end

  private

  def build_app
    Boto::App.new(namespace: ServerStreamsShop, env_name: "production", error_output: StringIO.new)
  end

  def bind_store
    plugin = Boto::Plugins::PubSub.new(env_name: "test", store: Boto::PubSub::MemoryStore.new,
                                       error_output: StringIO.new)
    ServerStreamsShop.bind_app(Boto::ProjectContext.new(name: "shop", env_name: "test", env: nil, plugins: [plugin]))
  end

  def run_server(server, &)
    Timeout.timeout(RUN_LIMIT_SECONDS) { server.run(&) }
  end

  def server_for(port, app, **)
    Boto::CLI::Server.new({ port => app }, host: HOST, **)
  end

  # The stream is attached to the registry before its headers go out, so a drain after this sees it open.
  def wait_for_status(outcome)
    sleep SETTLE until outcome.key?(:status) || outcome.key?(:error)
  end

  # Reads the status as soon as the headers arrive, then the body until the server ends it.
  def read_stream(port, outcome, path)
    internet = Async::HTTP::Internet.new
    response = internet.get("http://#{HOST}:#{port}#{path}")
    outcome[:status] = response.status
    response.read
  rescue StandardError => e
    outcome[:error] = e
  ensure
    internet&.close
  end

  def free_port
    server = TCPServer.new(HOST, 0)
    server.addr[1]
  ensure
    server&.close
  end

  def monotonic_now
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
