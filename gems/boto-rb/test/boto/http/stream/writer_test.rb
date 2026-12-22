# frozen_string_literal: true

require "test_helper"
require "async"

module Protocol
  module HTTP
    class RemoteError < StandardError; end
  end
end

class StreamWriterTest < Minitest::Test
  ROUTE = "/events"
  FAR_DEADLINE = 1000.0
  # Lets forward drain the messages pushed before the subscription closes (Subscription#close drops the queue).
  CLOSE_DELAY = 0.01
  STATUS = Class.new(Boto::Schema) { field :status, String }
  CLOCK_TIME = Class.new(Boto::Schema) { field :at, Time }
  EVENTS = { status: STATUS }.freeze

  # Accumulates the written text; fail_on: makes the nth write raise `error`.
  class FakeIO
    attr_reader :text, :flushes

    def initialize(fail_on: nil, error: Errno::EPIPE)
      @text = +""
      @flushes = 0
      @writes = 0
      @fail_on = fail_on
      @error = error
    end

    def write(chunk)
      @writes += 1
      raise @error if @writes == @fail_on

      @text << chunk
      chunk.bytesize
    end

    def flush = @flushes += 1
  end

  class RecordingObserver
    attr_reader :calls

    def initialize = @calls = []

    %i[opened rejected closed event_sent serialization_failed write_failed overflow].each do |hook|
      define_method(hook) { |*args| @calls << [hook, *args] }
    end
  end

  def build_writer(io: FakeIO.new, observer: RecordingObserver.new, clock: -> { 0.0 }, deadline: FAR_DEADLINE,
                   on_close: nil, heartbeat: 15, last_id: nil, events: EVENTS)
    Boto::Stream::Writer.new(io:, events:, route: ROUTE, heartbeat:, deadline:, last_id:, clock:, observer:, on_close:)
  end

  def channel_message(event, data, id: nil)
    Boto::PubSub::Message.new(channel: "c", event:, data:, id:)
  end

  def subscription = Boto::PubSub::Subscription.new(channels: ["c"], queue_size: 10)

  # Closes the subscription from a sibling fiber once the forward loop has drained what was pushed before.
  def forward_until_closed(writer, subscription, reason, after: nil)
    assert_raises(Boto::Stream::Closed) do
      Sync do |task|
        task.async do
          sleep CLOSE_DELAY
          subscription.close(reason)
        end
        writer.forward(subscription, after:)
      end
    end
  end

  def test_open_writes_the_retry_frame
    io = FakeIO.new
    build_writer(io:).open

    assert_equal "retry: 3000\n\n", io.text
    assert_equal 1, io.flushes
  end

  def test_emit_without_id_writes_one_event_frame
    io = FakeIO.new
    build_writer(io:).emit(:status, { status: "ok" })

    assert_equal "event: status\ndata: {\"status\":\"ok\"}\n\n", io.text
  end

  def test_emit_with_id_writes_the_id_line_first_and_tracks_last_id
    io = FakeIO.new
    writer = build_writer(io:)
    writer.emit(:status, { status: "ok" }, id: 7)

    assert_equal "id: 7\nevent: status\ndata: {\"status\":\"ok\"}\n\n", io.text
    assert_equal 7, writer.last_id
  end

  def test_emit_drops_fields_the_schema_does_not_declare
    io = FakeIO.new
    build_writer(io:).emit(:status, { status: "ok", extra: 1 })

    assert_equal "event: status\ndata: {\"status\":\"ok\"}\n\n", io.text
  end

  def test_emit_notifies_the_observer_once_per_event
    observer = RecordingObserver.new
    build_writer(observer:).emit(:status, { status: "ok" })

    assert_equal [[:event_sent, ROUTE]], observer.calls
  end

  def test_undeclared_event_raises_argument_error
    assert_raises(ArgumentError) { build_writer.emit(:unknown, {}) }
  end

  def test_invalid_ids_raise_argument_error
    ["a\nb", "a\rb", "a\0b", "a" * 257, :symbol].each do |bad|
      io = FakeIO.new
      assert_raises(ArgumentError) { build_writer(io:).emit(:status, { status: "ok" }, id: bad) }
      assert_empty io.text
    end
  end

  def test_heartbeat_writes_a_comment_frame
    io = FakeIO.new
    build_writer(io:).heartbeat

    assert_equal ":\n\n", io.text
  end

  def test_finish_writes_boto_end_and_closes_with_end
    io = FakeIO.new
    closes = []
    writer = build_writer(io:, on_close: ->(reason) { closes << reason })
    writer.finish

    assert_equal "event: boto.end\ndata: null\n\n", io.text
    assert_equal :end, writer.reason
    assert_equal [:end], closes
  end

  def test_close_with_reconnect_closes_without_writing
    io = FakeIO.new
    writer = build_writer(io:)
    writer.close(reconnect: true)

    assert_empty io.text
    assert_predicate writer, :closed?
    assert_equal :end, writer.reason
  end

  def test_close_is_idempotent_and_calls_on_close_once
    io = FakeIO.new
    closes = []
    writer = build_writer(io:, on_close: ->(reason) { closes << reason })
    writer.close
    writer.close
    writer.shutdown!(:shutdown)

    assert_equal "event: boto.end\ndata: null\n\n", io.text
    assert_equal [:end], closes
    assert_equal :end, writer.reason
  end

  def test_shutdown_closes_without_writing
    io = FakeIO.new
    writer = build_writer(io:)
    writer.shutdown!(:shutdown)

    assert_empty io.text
    assert_equal :shutdown, writer.reason
  end

  def test_serialization_failure_notifies_the_observer_and_reraises
    observer = RecordingObserver.new
    io = FakeIO.new
    writer = build_writer(io:, observer:)

    assert_raises(Boto::Schema::OutputError) { writer.emit(:status, {}) }
    assert_equal [[:serialization_failed, ROUTE]], observer.calls
    assert_empty io.text
  end

  def test_emit_after_close_raises_closed_with_the_reason
    writer = build_writer
    writer.close(reconnect: true)
    error = assert_raises(Boto::Stream::Closed) { writer.emit(:status, { status: "ok" }) }

    assert_equal :end, error.reason
  end

  def test_past_the_deadline_closes_with_max_duration_and_no_boto_end
    now = 5.0
    io = FakeIO.new
    closes = []
    writer = build_writer(io:, clock: -> { now }, deadline: 5.0, on_close: ->(reason) { closes << reason })
    error = assert_raises(Boto::Stream::Closed) { writer.emit(:status, { status: "ok" }) }

    assert_equal :max_duration, error.reason
    assert_empty io.text
    assert_equal [:max_duration], closes
  end

  def test_heartbeat_past_the_deadline_raises_closed
    writer = build_writer(clock: -> { 2.0 }, deadline: 1.0)
    error = assert_raises(Boto::Stream::Closed) { writer.heartbeat }

    assert_equal :max_duration, error.reason
  end

  def test_client_write_failures_close_with_client_and_raise
    [Errno::EPIPE, Errno::ECONNRESET, IOError, Protocol::HTTP::RemoteError].each do |error_class|
      io = FakeIO.new(fail_on: 2, error: error_class)
      observer = RecordingObserver.new
      closes = []
      writer = build_writer(io:, observer:, on_close: ->(reason) { closes << reason })
      writer.open
      error = assert_raises(Boto::Stream::Closed) { writer.emit(:status, { status: "ok" }) }

      assert_equal :client, error.reason
      assert_includes observer.calls, [:write_failed, ROUTE]
      assert_equal [:client], closes
    end
  end

  def test_boto_end_write_failure_closes_with_client_without_raising
    io = FakeIO.new(fail_on: 1, error: Errno::EPIPE)
    writer = build_writer(io:)

    writer.finish

    assert_equal :client, writer.reason
  end

  def test_unrelated_write_errors_propagate
    io = FakeIO.new(fail_on: 1, error: RuntimeError)

    assert_raises(RuntimeError) { build_writer(io:).open }
  end

  def test_forward_delivers_pushed_messages_in_order
    io = FakeIO.new
    writer = build_writer(io:)
    sub = subscription
    sub.push(channel_message(:status, { "status" => "a" }, id: 1))
    sub.push(channel_message(:status, { "status" => "b" }))
    forward_until_closed(writer, sub, :closed)

    assert_equal "id: 1\nevent: status\ndata: {\"status\":\"a\"}\n\n" \
                 "event: status\ndata: {\"status\":\"b\"}\n\n", io.text.delete_prefix("retry: 3000\n\n")
  end

  def test_forward_with_after_skips_integer_ids_up_to_the_cursor
    io = FakeIO.new
    writer = build_writer(io:)
    sub = subscription
    [3, 5, 6, "x"].each { |id| sub.push(channel_message(:status, { "status" => "v" }, id:)) }
    forward_until_closed(writer, sub, :closed, after: 5)

    assert_includes io.text, "id: 6\n"
    assert_includes io.text, "id: x\n"
    refute_includes io.text, "id: 3\n"
    refute_includes io.text, "id: 5\n"
  end

  def test_forward_skips_undeclared_events
    io = FakeIO.new
    writer = build_writer(io:)
    sub = subscription
    sub.push(channel_message(:unknown, { "status" => "x" }))
    sub.push(channel_message(:status, { "status" => "ok" }))
    forward_until_closed(writer, sub, :closed)

    assert_equal "event: status\ndata: {\"status\":\"ok\"}\n\n", io.text
  end

  def test_forward_with_a_frame_writes_any_event_with_the_frame_data_and_skips_the_declared_check
    io = FakeIO.new
    writer = build_writer(io:, events: {})
    sub = subscription
    sub.push(channel_message(:order_placed, { "secret" => "x" }, id: 4))
    sub.push(channel_message(:order_placed, { "secret" => "y" }))
    frame = ->(message) { { channel: message.channel } }
    assert_raises(Boto::Stream::Closed) do
      Sync do |task|
        task.async do
          sleep CLOSE_DELAY
          sub.close(:closed)
        end
        writer.forward(sub, after: 3, frame:)
      end
    end

    assert_equal "id: 4\nevent: order_placed\ndata: {\"channel\":\"c\"}\n\n" \
                 "event: order_placed\ndata: {\"channel\":\"c\"}\n\n", io.text.delete_prefix("retry: 3000\n\n")
  end

  def test_forward_coerces_json_times_back_to_the_same_iso_8601
    io = FakeIO.new
    writer = build_writer(io:, events: { at: CLOCK_TIME })
    sub = subscription
    sub.push(channel_message(:at, { "at" => "2026-12-03T10:00:00.000Z" }))
    forward_until_closed(writer, sub, :closed)

    assert_includes io.text, "data: {\"at\":\"2026-12-03T10:00:00.000Z\"}\n\n"
  end

  def test_forward_with_an_invalid_message_counts_as_serialization_failure
    observer = RecordingObserver.new
    writer = build_writer(observer:)
    sub = subscription
    sub.push(channel_message(:status, {}))

    assert_raises(Boto::Types::Invalid) do
      Sync do |task|
        task.async do
          sleep CLOSE_DELAY
          sub.close(:closed)
        end
        writer.forward(sub)
      end
    end
    assert_equal [[:serialization_failed, ROUTE]], observer.calls
  end

  def test_forward_maps_the_subscription_reason_to_the_stream_reason
    { overflow: :overflow, shutdown: :shutdown, draining: :shutdown, pubsub: :pubsub, unavailable: :pubsub,
      closed: :end }.each do |subscription_reason, stream_reason|
      writer = build_writer
      error = assert_raises(Boto::Stream::Closed) do
        Sync do |task|
          sub = subscription
          task.async do
            sleep CLOSE_DELAY
            sub.close(subscription_reason)
          end
          writer.forward(sub)
        end
      end

      assert_equal stream_reason, error.reason
      assert_equal stream_reason, writer.reason
    end
  end

  def test_forward_sends_a_heartbeat_while_idle
    io = FakeIO.new
    writer = build_writer(io:, heartbeat: 0.02)
    sub = subscription
    assert_raises(Boto::Stream::Closed) do
      Sync do |task|
        task.async do |closer|
          # Closes once the heartbeat is there; the limit only ends a broken run.
          closer.with_timeout(5) { sleep 0.01 until io.text.include?(":\n\n") }
        ensure
          sub.close(:closed)
        end
        writer.forward(sub)
      end
    end

    assert_includes io.text, ":\n\n"
  end

  def test_on_close_runs_once_when_forward_closes_the_stream
    closes = []
    writer = build_writer(on_close: ->(reason) { closes << reason })
    sub = subscription
    sub.push(channel_message(:status, { "status" => "ok" }))
    forward_until_closed(writer, sub, :overflow)

    assert_equal [:overflow], closes
  end
end
