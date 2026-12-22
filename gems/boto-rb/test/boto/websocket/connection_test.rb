# frozen_string_literal: true

require "test_helper"
require "async"
require "json"
require "protocol/websocket"
require "socket"
require "stringio"

class WebSocketConnectionTest < Minitest::Test
  ROUTE = "/chat"
  HEARTBEAT = 0.05
  LINGER = 0.05
  MASK = "\x01\x02\x03\x04".b
  READ_LIMIT = 1 << 20
  # Fills the socket buffer of a client that never reads, so the next write blocks.
  BIG_STATUS = "x" * 4096
  MESSAGE = Class.new(Boto::Schema) { field :text, String }
  STATUS = Class.new(Boto::Schema) { field :status, String }
  CONTRACT = Boto::WebSocket::Contract.new(receives: { message: MESSAGE }, sends: { status: STATUS })
  LIMITS = Boto::Configuration::Sockets::DEFAULTS
  Rig = Struct.new(:connection, :registry, :observer, :log, :subscription)

  # Records the observer hooks the connection and its socket report.
  class RecordingObserver
    attr_reader :calls

    def initialize = @calls = []

    %i[opened closed event_sent serialization_failed write_failed overflow].each do |hook|
      define_method(hook) { |*args| @calls << [hook, *args] }
    end
  end

  def pair = ::Socket.pair(:UNIX, :STREAM)

  def monotonic = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  def subscription = Boto::PubSub::Subscription.new(channels: ["c"], queue_size: 10)

  def rig(block, subscription: self.subscription, deadline: Float::INFINITY, registry: nil,
          linger: LINGER)
    registry ||= Boto::Stream::Registry.new(max_connections: 10, max_per_client: 10)
    log = StringIO.new
    observer = RecordingObserver.new
    ticket = registry.reserve(ROUTE, "client")
    connection = Boto::WebSocket::Connection.new(contract: CONTRACT, route: ROUTE, block:,
                                                 subscriptions: [subscription], ticket:, registry:,
                                                 limits: LIMITS, heartbeat: HEARTBEAT, deadline:,
                                                 error_output: log, observer:, linger:)
    Rig.new(connection, registry, observer, log, subscription)
  end

  # Runs the connection to its end inside a reactor, so the heartbeat and the drain fibers can run.
  def serve(test_rig, io) = Sync { test_rig.connection.call(io) }

  # The bytes of a masked text frame, as a client sends it.
  def client_text(text)
    buffer = StringIO.new(String.new(encoding: Encoding::BINARY))
    frame = ::Protocol::WebSocket::TextFrame.new(true, mask: MASK).pack(text)
    ::Protocol::WebSocket::Framer.new(buffer).write_frame(frame)
    buffer.string
  end

  # The frames the server wrote to the client, read until the server closes its end.
  def server_frames(io)
    framer = ::Protocol::WebSocket::Framer.new(io)
    frames = []
    loop { frames << framer.read_frame(READ_LIMIT) }
  rescue EOFError
    frames
  end

  def close_code(frames) = frames.last.unpack.first

  def closed_reasons(test_rig)
    test_rig.observer.calls.select { |call| call.first == :closed }.map { |call| call[2] }
  end

  def test_a_block_that_ends_closes_with_1000_and_releases_everything
    server, client = pair
    test_rig = rig(->(_socket) {})
    serve(test_rig, server)

    assert_equal 1000, close_code(server_frames(client))
    assert_equal %i[opened closed], test_rig.observer.calls.map(&:first)
    assert_equal [:end], closed_reasons(test_rig)
    assert_equal 0, test_rig.registry.count
    assert_predicate test_rig.subscription, :closed?
  end

  def test_a_client_that_closes_after_the_close_frame_ends_the_connection_before_the_linger
    server, client = pair
    test_rig = rig(->(_socket) {}, linger: 5)
    started = monotonic
    Sync do |task|
      task.async { test_rig.connection.call(server) }
      client.write(client_text("late"))
      assert_equal 1000, close_code(server_frames(client))
      client.close
    end

    assert_operator monotonic - started, :<, 2
    assert_equal 0, test_rig.registry.count
  end

  def test_a_client_that_never_stops_sending_is_cut_at_the_linger
    server, client = pair
    test_rig = rig(->(_socket) {})
    Sync do |task|
      sender = task.async { loop { client.write(BIG_STATUS) } }
      task.with_timeout(2) { test_rig.connection.call(server) }
      sender.stop
    end

    assert_predicate server, :closed?
    assert_equal 0, test_rig.registry.count
  end

  def test_an_error_in_the_block_closes_with_1011_and_only_the_log_has_the_message
    server, client = pair
    test_rig = rig(->(_socket) { raise "secret detail" })
    serve(test_rig, server)

    frames = server_frames(client)
    assert_equal 1011, close_code(frames)
    assert_equal "socket #{ROUTE} failed: RuntimeError: secret detail\n", test_rig.log.string
    refute_includes frames.map { |frame| frame.unpack.to_s }.join, "secret detail"
    assert_predicate test_rig.subscription, :closed?
  end

  def test_a_not_implemented_error_in_the_block_is_logged_and_closes_with_internal_error
    server, client = pair
    test_rig = rig(->(_socket) { raise NotImplementedError, "later" })
    serve(test_rig, server)

    assert_equal 1011, close_code(server_frames(client))
    assert_includes test_rig.log.string, "NotImplementedError: later"
  end

  def test_a_client_that_leaves_ends_the_block_with_reason_client
    server, client = pair
    test_rig = rig(->(socket) { socket.each { nil } })
    client.close
    serve(test_rig, server)

    assert_equal [:client], closed_reasons(test_rig)
    assert_equal 0, test_rig.registry.count
  end

  def test_the_heartbeat_pings_an_idle_client
    server, client = pair
    test_rig = rig(->(_socket) { sleep 0.2 })
    serve(test_rig, server)

    pings = server_frames(client).count { |frame| frame.is_a?(::Protocol::WebSocket::PingFrame) }
    assert_operator pings, :>=, 1
  end

  def test_a_silent_client_ends_at_max_duration
    server, _client = pair
    test_rig = rig(->(socket) { socket.each { nil } }, deadline: monotonic + 0.1)
    started = monotonic
    serve(test_rig, server)

    assert_equal [:max_duration], closed_reasons(test_rig)
    assert_operator monotonic - started, :<, 2.0
    assert_equal 0, test_rig.registry.count
  end

  def test_a_drain_before_the_attach_closes_the_connection_at_once
    server, client = pair
    test_rig = rig(->(socket) { socket.each { nil } })
    test_rig.registry.drain!
    serve(test_rig, server)

    assert_equal [:shutdown], closed_reasons(test_rig)
    assert_equal 1001, close_code(server_frames(client))
  end

  def test_a_drain_after_the_attach_closes_a_connection_waiting_for_the_client
    server, client = pair
    test_rig = rig(->(socket) { socket.each { nil } })
    Sync do |task|
      serving = task.async { test_rig.connection.call(server) }
      sleep 0.05
      test_rig.registry.drain!
      serving.wait
    end

    assert_equal [:shutdown], closed_reasons(test_rig)
    assert_equal 1001, close_code(server_frames(client))
  end

  def test_a_drain_returns_at_once_even_when_a_client_never_reads
    server, _client = pair
    test_rig = rig(->(socket) { loop { socket.emit(:status, { status: BIG_STATUS }) } })
    grace = Boto::WebSocket::Connection::CLOSE_GRACE
    Sync do |task|
      serving = task.async { test_rig.connection.call(server) }
      sleep 0.05
      started = monotonic
      test_rig.registry.drain!
      drain_time = monotonic - started
      serving.wait
      total = monotonic - started

      assert_operator drain_time, :<, 0.5
      assert_operator total, :>=, grace * 0.9
      assert_operator total, :<, grace + 1.0
    end
    assert_equal [:shutdown], closed_reasons(test_rig)
  end

  def test_close_without_a_call_frees_the_slot_and_is_not_reported_closed
    test_rig = rig(->(_socket) {})
    assert_equal 1, test_rig.registry.count

    test_rig.connection.close

    assert_equal 0, test_rig.registry.count
    assert_empty test_rig.observer.calls
  end

  def test_close_is_idempotent_and_frees_the_slot_once
    server, _client = pair
    test_rig = rig(->(_socket) {})
    serve(test_rig, server)
    test_rig.registry.reserve(ROUTE, "other")

    2.times { test_rig.connection.close }

    assert_equal 1, test_rig.registry.count
    assert_equal 1, test_rig.observer.calls.count { |call| call.first == :closed }
  end

  def test_an_error_on_the_relay_is_logged_and_closes_with_internal_error
    server, client = pair
    sub = subscription
    sub.push(Boto::PubSub::Message.new(channel: "c", event: :status, data: { "status" => 1 }, id: nil))
    test_rig = rig(->(socket) { socket.relay(sub) && socket.each { nil } }, subscription: sub)
    serve(test_rig, server)

    assert_equal 1011, close_code(server_frames(client))
    assert_includes test_rig.log.string, "socket #{ROUTE} failed: Boto::Types::Invalid"
  end

  def test_the_block_reads_client_messages_and_emits_events
    server, client = pair
    test_rig = rig(->(socket) { socket.each { |message| socket.emit(:status, { status: message.data.text }) } })
    client.write(client_text(JSON.generate({ "event" => "message", "data" => { "text" => "hi" } })))
    client.close_write
    serve(test_rig, server)

    events = server_frames(client).grep(::Protocol::WebSocket::TextFrame).map { |frame| JSON.parse(frame.unpack) }
    assert_equal [{ "event" => "status", "data" => { "status" => "hi" } }], events
  end
end
