# frozen_string_literal: true

require "test_helper"
require "async"
require "socket"
require "stringio"
require "timeout"
require "support/websocket_client"

# The endpoints of a small project: the server serves them the way `boto run` does.
module ServerSocketsShop
  extend Boto::ProjectApp::Namespace

  class Say < Boto::Schema
    field :text, String
  end

  # Echoes every message until the client closes; the protocol errors of the tests end this block.
  class Echo < Boto::Endpoint
    get "/echo"
    socket receives: { say: Say }, sends: { say: Say }

    def call
      connect do |socket|
        socket.each { |message| socket.emit :say, { text: message.data.text } }
      end
    end
  end

  class Gone < Boto::Endpoint
    get "/gone"
    socket receives: { say: Say }

    def call = not_found
  end

  # Never reads and never ends: only the drain cut ends it.
  class Hold < Boto::Endpoint
    get "/hold"
    socket receives: { say: Say }

    def call = connect { |_socket| sleep 5 }
  end

  # Writes until the client stops reading and the kernel buffers are full.
  class Flood < Boto::Endpoint
    get "/flood"
    socket receives: { say: Say }, sends: { say: Say }

    def call
      connect do |socket|
        loop do
          socket.emit :say, { text: "x" * 64_000 }
          sleep 0 # yields to the reactor, which a loop of writes that never waits would hog
        end
      end
    end
  end
end

class Boto::CLI::ServerSocketsTest < Minitest::Test
  HOST = "127.0.0.1"
  ECHO = "/echo"
  BOTO_V1 = "boto.v1"
  ACCEPT = "s3pPLMBiTxaQ9kYGzzhZRbK+xOo="
  PROBLEM_TYPE = "application/problem+json"
  IO_TIMEOUT = 1
  HEARTBEAT = 0.3
  SHORT_MAX_DURATION = 1
  LONG_MAX_DURATION = 30
  MAX_MESSAGE_SIZE = 1024
  MESSAGES_PER_SECOND = 5
  OVERSIZED_BYTES = 1024 * 1024
  # After the offence the client keeps sending more than the server reads at once, so the close meets bytes still
  # in the kernel buffer; small messages would all fit in the server's read buffer and hide a reset.
  BULK_COUNT = 1_100
  BULK_TEXT = "x" * 900
  REPEATS = 20
  RUN_LIMIT = 30
  GENEROUS = 2
  SHORT_DRAIN = 0.3
  GRACE = 1.5
  PUMP_SECONDS = 2.5
  FLOOD_SETTLE = 0.3
  POLL = 0.02
  CLOSE_DEADLINE = 2
  # Errors of the write side when the server closes before the client has written everything; the close frame
  # must still be readable, so these are tolerated and a failure can only come from the read.
  WRITE_RESETS = [Errno::EPIPE, Errno::ECONNRESET].freeze

  def test_echoes_each_message_back
    serve(build_app) do |_drain|
      client = connect(ECHO)
      client.send_event("say", { "text" => "hi" })

      assert_equal({ "event" => "say", "data" => { "text" => "hi" } }, client.read_event)
      client.close
    end
  end

  def test_upgrade_answers_101_with_the_accept_digest_and_the_subprotocol
    serve(build_app) do |_drain|
      client = connect(ECHO)

      assert_equal 101, client.status
      assert_equal ACCEPT, client.headers["sec-websocket-accept"]
      assert_equal BOTO_V1, client.headers["sec-websocket-protocol"]
      client.close
    end
  end

  def test_missing_endpoint_answers_404_as_problem_json
    serve(build_app) do |_drain|
      client = connect("/gone")

      assert_equal 404, client.status
      assert_equal PROBLEM_TYPE, client.headers["content-type"]
      client.close
    end
  end

  def test_plain_get_answers_426_as_problem_json
    serve(build_app) do |_drain|
      client = connect(ECHO, upgrade: false)

      assert_equal 426, client.status
      assert_equal PROBLEM_TYPE, client.headers["content-type"]
      assert_equal "13", client.headers["sec-websocket-version"]
      client.close
    end
  end

  def test_the_handshake_logs_no_hop_header_warning
    output = console_output do
      serve(build_app) do |_drain|
        upgraded = connect(ECHO)
        upgraded.close
        refused = connect(ECHO, upgrade: false)
        refused.close
      end
    end

    refute_includes output, "Ignoring hop headers"
  end

  def test_a_silent_client_that_answers_pings_outlives_the_io_timeout
    serve(build_app(streams: streams(LONG_MAX_DURATION))) do |_drain|
      client = connect(ECHO)
      client.pump(PUMP_SECONDS)

      assert_operator client.pings_answered, :positive?
      client.send_event("say", { "text" => "still here" })
      assert_equal({ "event" => "say", "data" => { "text" => "still here" } }, client.read_event)
      client.close
    end
  end

  def test_a_client_that_does_not_answer_pings_is_cut_near_the_io_timeout_and_frees_its_slot
    app = build_app(streams: streams(LONG_MAX_DURATION))
    serve(app) do |_drain|
      client = connect(ECHO, respond_to_pings: false)
      assert_equal 1, app.streams.count

      freed_after = seconds_until_free(app, IO_TIMEOUT + GRACE)
      client.close

      assert_operator freed_after, :<, IO_TIMEOUT + GRACE, "the slot must come back near the io timeout"
    end
  end

  def test_max_duration_closes_with_going_away
    serve(build_app(streams: streams(SHORT_MAX_DURATION))) do |_drain|
      client = connect(ECHO)
      started = monotonic_now

      assert_equal 1001, client.read_close
      assert_operator monotonic_now - started, :<, SHORT_MAX_DURATION + GRACE
      client.close
    end
  end

  def test_drain_closes_an_open_socket_with_1001_and_returns_true_after_it_ends
    app = build_app(streams: streams(LONG_MAX_DURATION))
    serve(app) do |drain|
      client = connect(ECHO)
      task = drain.call(GENEROUS)

      assert_equal 1001, client.read_close
      assert task.wait, "the drain must report that the socket ended in time"
      assert_equal 0, app.streams.count
      client.close
    end
  end

  def test_drain_cuts_a_block_that_outlasts_the_timeout_and_returns_false
    app = build_app(streams: streams(LONG_MAX_DURATION))
    serve(app) do |drain|
      client = connect("/hold")
      task = drain.call(SHORT_DRAIN)

      refute task.wait, "a block that never ends must make the drain report a cut"
      assert_operator seconds_until_free(app, CLOSE_DEADLINE), :<, CLOSE_DEADLINE
      client.close
    end
  end

  def test_a_client_that_does_not_read_does_not_delay_the_drain_past_two_seconds
    app = build_app(streams: streams(LONG_MAX_DURATION))
    serve(app) do |drain|
      client = connect("/flood")
      sleep FLOOD_SETTLE
      started = monotonic_now
      task = drain.call(GENEROUS * 3)
      drained = task.wait

      assert_operator monotonic_now - started, :<, GENEROUS, "a stuck client must not hold the drain"
      assert drained
      client.close
    end
  end

  def test_an_oversized_message_gets_close_1009_not_a_reset
    serve(build_app) do |_drain|
      REPEATS.times do
        client = connect(ECHO)
        write_until_closed { client.send_text("x" * OVERSIZED_BYTES) }

        assert_equal 1009, client.read_close
        client.close
      end
    end
  end

  def test_a_burst_over_messages_per_second_gets_close_1008_not_a_reset
    serve(build_app) do |_drain|
      REPEATS.times do
        client = connect(ECHO)
        write_until_closed { BULK_COUNT.times { client.send_event("say", { "text" => BULK_TEXT }) } }

        assert_equal 1008, client.read_close
        client.close
      end
    end
  end

  def test_malformed_json_gets_close_1007_not_a_reset
    serve(build_app) do |_drain|
      REPEATS.times do
        client = connect(ECHO)
        write_until_closed do
          client.send_text("{not json")
          BULK_COUNT.times { client.send_event("say", { "text" => BULK_TEXT }) }
        end

        assert_equal 1007, client.read_close
        client.close
      end
    end
  end

  def test_a_binary_message_gets_close_1003_not_a_reset
    serve(build_app) do |_drain|
      REPEATS.times do
        client = connect(ECHO)
        write_until_closed do
          client.send_frame(::Protocol::WebSocket::BinaryFrame, "\x00\x01".b)
          BULK_COUNT.times { client.send_event("say", { "text" => BULK_TEXT }) }
        end

        assert_equal 1003, client.read_close
        client.close
      end
    end
  end

  private

  def build_app(streams: streams(LONG_MAX_DURATION))
    sockets = Boto::Configuration::Sockets::DEFAULTS.with(max_message_size: MAX_MESSAGE_SIZE,
                                                          messages_per_second: MESSAGES_PER_SECOND)
    Boto::App.new(namespace: ServerSocketsShop, env_name: "production", error_output: StringIO.new,
                  streams:, sockets:)
  end

  def streams(max_duration)
    Boto::Configuration::Streams::DEFAULTS.with(heartbeat: HEARTBEAT, max_duration:)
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
