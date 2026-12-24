# frozen_string_literal: true

require "async"
require "socket"
require "stringio"
require "timeout"
require "support/server_sockets_shop"
require "support/websocket_client"

# Serves ServerSocketsShop on a real port the way `boto run` does, and polls the registry and the store with a deadline.
module ServerSocketsHelpers
  HOST = "127.0.0.1"
  BOTO_V1 = "boto.v1"
  IO_TIMEOUT = 1
  HEARTBEAT = 0.3
  LONG_MAX_DURATION = 30
  MAX_MESSAGE_SIZE = 1024
  MESSAGES_PER_SECOND = 5
  RUN_LIMIT = 30
  GENEROUS = 2
  POLL = 0.02
  # Errors of the write side when the server closes before the client has written everything; the close frame
  # must still be readable, so these are tolerated and a failure can only come from the read.
  WRITE_RESETS = [Errno::EPIPE, Errno::ECONNRESET].freeze

  private

  def build_app(streams: streams(LONG_MAX_DURATION), error_output: StringIO.new)
    sockets = Boto::Configuration::Sockets::DEFAULTS.with(max_message_size: MAX_MESSAGE_SIZE,
                                                          messages_per_second: MESSAGES_PER_SECOND)
    Boto::App.new(namespace: ServerSocketsShop, env_name: "production", error_output:, streams:, sockets:)
  end

  def streams(max_duration)
    Boto::Configuration::Streams::DEFAULTS.with(heartbeat: HEARTBEAT, max_duration:)
  end

  # The shop's :pubsub plugin, on a store the test can read and publish to.
  def bind_store
    store = Boto::PubSub::MemoryStore.new
    plugin = Boto::Plugins::PubSub.new(env_name: "production", store:, error_output: StringIO.new)
    context = Boto::ProjectContext.new(name: "shop", env_name: "production", env: nil, plugins: [plugin])
    ServerSocketsShop.bind_app(context)
    store
  end

  # Binds the port before the reactor runs, then yields the port and a drain starter. The drain starter returns a
  # task whose value is the drain result. A test that never drains is drained at the end, so the server stops.
  def serve(app)
    @port = free_port
    server = Boto::CLI::Server.new({ @port => app }, host: HOST, io_timeout: IO_TIMEOUT)
    server.bind
    drain_started = false
    drain = lambda do |timeout|
      drain_started = true
      Async::Task.current.async { server.drain(delay: 0, timeout:) }
    end
    failure = nil
    Timeout.timeout(RUN_LIMIT) do
      server.run do
        yield drain
      rescue StandardError, Minitest::Assertion => e
        # The reactor logs an exception of a task and moves on, so the test would pass with its asserts skipped.
        failure = e
      ensure
        server.drain(delay: 0, timeout: GENEROUS) unless drain_started
      end
    end
    raise failure if failure
  end

  def connect(path, **)
    WebSocketClient.connect(@port, path, protocols: [BOTO_V1], **)
  end

  # Writes that the server cuts short are expected; the reads after them decide the outcome.
  def write_until_closed
    yield
  rescue *WRITE_RESETS
    nil
  end

  # Polls the registry until the slot is free; returns the seconds it took, or the limit when it never frees.
  def seconds_until_free(app, limit)
    started = monotonic_now
    sleep POLL until slots_taken(app).zero? || monotonic_now - started > limit
    monotonic_now - started
  end

  # Polls the block until it is true; false when the limit passes first.
  def wait_until(limit)
    started = monotonic_now
    loop do
      return true if yield
      return false if monotonic_now - started > limit

      sleep POLL
    end
  end

  def slots_taken(app) = app.streams.count

  # Captures the Console warnings of the block (the hop header warning goes through Console).
  def console_output
    output = StringIO.new
    original = Console.logger
    Console.logger = Console::Logger.new(Console::Output::Serialized.new(output))
    yield
    output.string
  ensure
    Console.logger = original
  end

  def free_port
    server = TCPServer.new(HOST, 0)
    server.addr[1]
  ensure
    server&.close
  end

  def monotonic_now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
end
