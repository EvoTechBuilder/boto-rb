# frozen_string_literal: true

require "test_helper"
require "async"
require "json"
require "securerandom"

class WebSocketSocketTest < Minitest::Test
  ROUTE = "/chat"
  FAR_DEADLINE = 1000.0
  # Lets the relay fiber drain what was pushed before the subscription closes (Subscription#close drops the queue).
  CLOSE_DELAY = 0.01
  MAX_ID = "x" * 257
  MESSAGE = Class.new(Boto::Schema) { field :text, String }
  OPTIONAL = Class.new(Boto::Schema) { field :note, String, required: false }
  STATUS = Class.new(Boto::Schema) { field :status, String }
  BROKEN = Class.new { def self.serialize(_data) = raise(TypeError, "cannot serialize") }
  RECEIVES = { message: MESSAGE, ping: OPTIONAL }.freeze
  SENDS = { status: STATUS, broken: BROKEN }.freeze
  Contract = Struct.new(:receives, :sends)
  Rig = Struct.new(:socket, :frames, :observer)

  # Replays `reads` (Strings, Exceptions or nil for a gone client); records the writes and the close codes.
  class FakeFrames
    attr_reader :written, :closes, :pings

    def initialize(reads, write_result: true)
      @reads = reads
      @written = []
      @closes = []
      @pings = 0
      @write_result = write_result
    end

    def ping
      @pings += 1
      @write_result
    end

    def read
      item = @reads.shift
      raise item if item.is_a?(Exception)

      item
    end

    def write(text)
      @written << text
      @write_result
    end

    def close(code) = @closes << code
  end

  class RecordingObserver
    attr_reader :calls

    def initialize = @calls = []

    %i[opened rejected closed event_sent serialization_failed write_failed overflow].each do |hook|
      define_method(hook) { |*args| @calls << [hook, *args] }
    end
  end

  def client(event, data: nil, id: nil)
    frame = { "event" => event }
    frame["data"] = data unless data.nil?
    frame["id"] = id unless id.nil?
    JSON.generate(frame)
  end

  def rig(reads: [], write_result: true, clock: -> { 0.0 }, deadline: FAR_DEADLINE, sends: SENDS)
    frames = FakeFrames.new(reads, write_result:)
    observer = RecordingObserver.new
    socket = Boto::WebSocket::Socket.new(frames:, contract: Contract.new(RECEIVES, sends), route: ROUTE,
                                         deadline:, clock:, observer:)
    Rig.new(socket, frames, observer)
  end

  def collect(socket) = Enumerator.new { |yielder| socket.each { |message| yielder << message } }.to_a

  def app_error = raise("app")

  def written(frames) = frames.written.map { |text| JSON.parse(text) }

  def test_each_yields_the_declared_message_with_its_data_and_id
    test_rig = rig(reads: [client("message", data: { "text" => "hi" }, id: 7)])
    messages = collect(test_rig.socket)

    assert_equal 1, messages.size
    assert_equal :message, messages.first.event
    assert_equal "hi", messages.first.data.text
    assert_equal 7, messages.first.id
    assert_equal :client, test_rig.socket.reason
  end

  def test_string_ids_within_the_limit_are_kept
    test_rig = rig(reads: [client("message", data: { "text" => "a" }, id: "abc")])

    assert_equal "abc", collect(test_rig.socket).first.id
  end

  def test_ids_that_are_not_integer_or_short_string_are_dropped
    [1.5, MAX_ID].each do |id|
      test_rig = rig(reads: [client("message", data: { "text" => "a" }, id:)])

      assert_nil collect(test_rig.socket).first.id
    end
  end

  def test_missing_data_is_coerced_from_an_empty_object
    test_rig = rig(reads: [client("ping")])

    assert_nil collect(test_rig.socket).first.data.note
  end

  def test_malformed_json_closes_with_invalid_payload
    test_rig = rig(reads: ["{nope"])

    assert_empty collect(test_rig.socket)
    assert_equal [1007], test_rig.frames.closes
    assert_equal :error, test_rig.socket.reason
  end

  def test_text_that_is_not_an_event_object_closes_with_invalid_payload
    ["[1]", '{"data":{}}', '{"event":3}'].each do |text|
      test_rig = rig(reads: [text])
      collect(test_rig.socket)

      assert_equal [1007], test_rig.frames.closes, text
      assert_equal :error, test_rig.socket.reason
    end
  end

  def test_undeclared_event_is_answered_with_boto_error_and_reading_goes_on
    test_rig = rig(reads: [client("nope", data: {}), client("message", data: { "text" => "ok" })])
    messages = collect(test_rig.socket)

    expected = {
      "event" => "boto.error",
      "data" => { "event" => "nope", "errors" => [{ "param" => "event", "message" => "is not declared" }] }
    }
    assert_equal expected, written(test_rig.frames).first
    assert_equal ["ok"], messages.map { |message| message.data.text }
    assert_equal :client, test_rig.socket.reason
  end

  def test_invalid_data_is_answered_with_the_422_errors_and_reading_goes_on
    test_rig = rig(reads: [client("message", data: { "text" => 1 }), client("message", data: { "text" => "ok" })])
    messages = collect(test_rig.socket)

    answer = written(test_rig.frames).first
    assert_equal "boto.error", answer["event"]
    assert_equal "message", answer["data"]["event"]
    assert_equal ["text"], answer["data"]["errors"].map { |error| error["param"] }
    assert_equal 1, messages.size
  end

  def test_client_event_name_never_becomes_a_symbol
    name = "novo_#{SecureRandom.hex(8)}"
    test_rig = rig(reads: [client(name, data: {})])
    before = Symbol.all_symbols.size
    collect(test_rig.socket)

    assert_equal before, Symbol.all_symbols.size
  end

  def test_each_without_a_block_raises_argument_error
    assert_raises(ArgumentError) { rig.socket.each }
  end

  def test_a_gone_client_closes_as_client
    test_rig = rig(reads: [])
    collect(test_rig.socket)

    assert_equal :client, test_rig.socket.reason
    assert_equal [1001], test_rig.frames.closes
  end

  def test_a_read_timeout_closes_as_client_with_going_away
    test_rig = rig(reads: [IO::TimeoutError.new("timed out")])
    collect(test_rig.socket)

    assert_equal :client, test_rig.socket.reason
    assert_equal [1001], test_rig.frames.closes
  end

  def test_violation_closes_with_its_code
    test_rig = rig(reads: [Boto::WebSocket::Violation.new(1002, "bad frame")])
    collect(test_rig.socket)

    assert_equal [1002], test_rig.frames.closes
    assert_equal :error, test_rig.socket.reason
  end

  def test_client_failure_on_read_closes_as_client
    test_rig = rig(reads: [Errno::ECONNRESET.new])
    collect(test_rig.socket)

    assert_equal :client, test_rig.socket.reason
    assert_equal [1001], test_rig.frames.closes
  end

  def test_other_read_errors_propagate
    test_rig = rig(reads: [RuntimeError.new("boom")])

    assert_raises(RuntimeError) { collect(test_rig.socket) }
    assert_nil test_rig.socket.reason
  end

  def test_errors_from_the_block_pass_through_without_closing
    test_rig = rig(reads: [client("message", data: { "text" => "x" })])

    assert_raises(RuntimeError) { test_rig.socket.each { app_error } }
    assert_nil test_rig.socket.reason
    assert_empty test_rig.frames.closes
  end

  def test_an_expired_deadline_closes_before_reading
    test_rig = rig(reads: [client("message", data: { "text" => "x" })], clock: -> { 5.0 }, deadline: 1.0)

    assert_empty collect(test_rig.socket)
    assert_equal :max_duration, test_rig.socket.reason
    assert_equal [1001], test_rig.frames.closes
  end

  def test_emit_writes_the_event_frame
    test_rig = rig
    test_rig.socket.emit(:status, { status: "ok" })

    assert_equal [{ "event" => "status", "data" => { "status" => "ok" } }], written(test_rig.frames)
  end

  def test_emit_writes_the_id_when_given
    test_rig = rig
    test_rig.socket.emit(:status, { status: "ok" }, id: 7)

    assert_equal 7, written(test_rig.frames).first["id"]
  end

  def test_emit_undeclared_event_raises_argument_error
    error = assert_raises(ArgumentError) { rig.socket.emit(:unknown, {}) }

    assert_equal "undeclared event: :unknown", error.message
  end

  def test_emit_rejects_ids_that_are_not_nil_integer_or_short_string
    [1.5, MAX_ID].each do |id|
      assert_raises(ArgumentError) { rig.socket.emit(:status, { status: "ok" }, id:) }
    end
  end

  def test_emit_notifies_the_observer_once_per_event
    test_rig = rig
    test_rig.socket.emit(:status, { status: "ok" })

    assert_equal [[:event_sent, ROUTE]], test_rig.observer.calls
  end

  def test_emit_on_a_closed_socket_raises_closed_with_the_reason
    test_rig = rig
    test_rig.socket.close
    error = assert_raises(Boto::Stream::Closed) { test_rig.socket.emit(:status, { status: "ok" }) }

    assert_equal :end, error.reason
    assert_empty test_rig.frames.written
  end

  def test_emit_after_the_deadline_closes_with_max_duration
    test_rig = rig(clock: -> { 5.0 }, deadline: 1.0)

    error = assert_raises(Boto::Stream::Closed) { test_rig.socket.emit(:status, { status: "ok" }) }
    assert_equal :max_duration, error.reason
    assert_equal [1001], test_rig.frames.closes
  end

  def test_a_failed_write_closes_as_client_and_notifies_the_observer
    test_rig = rig(write_result: false)

    error = assert_raises(Boto::Stream::Closed) { test_rig.socket.emit(:status, { status: "ok" }) }
    assert_equal :client, error.reason
    assert_includes test_rig.observer.calls, [:write_failed, ROUTE]
    assert_equal [1001], test_rig.frames.closes
  end

  def test_a_serialization_failure_is_reported_and_raised
    test_rig = rig

    assert_raises(TypeError) { test_rig.socket.emit(:broken, {}) }
    assert_includes test_rig.observer.calls, [:serialization_failed, ROUTE]
    assert_empty test_rig.frames.written
  end

  def test_close_sends_1000_with_reason_end
    test_rig = rig
    test_rig.socket.close

    assert_equal :end, test_rig.socket.reason
    assert_equal [1000], test_rig.frames.closes
    assert_predicate test_rig.socket, :closed?
  end

  def test_close_with_reconnect_sends_1001_with_reason_end
    test_rig = rig
    test_rig.socket.close(reconnect: true)

    assert_equal :end, test_rig.socket.reason
    assert_equal [1001], test_rig.frames.closes
  end

  def test_only_the_first_close_counts
    test_rig = rig
    test_rig.socket.shutdown!(1011, :error)
    test_rig.socket.close

    assert_equal :error, test_rig.socket.reason
    assert_equal [1011], test_rig.frames.closes
  end

  def test_a_second_close_is_a_no_op
    test_rig = rig
    test_rig.socket.close(reconnect: true)
    test_rig.socket.close

    assert_equal [1001], test_rig.frames.closes
  end

  # Runs the relay in a reactor; the subscription is closed with `reason` after the fiber drained the queue.
  def relay(test_rig, subscription, after: nil, reason: :closed)
    Sync do |task|
      test_rig.socket.relay(subscription, after:)
      task.async do
        sleep CLOSE_DELAY
        subscription.close(reason)
      end
    end
  end

  def subscription = Boto::PubSub::Subscription.new(channels: ["c"], queue_size: 10)

  def push(subscription, event, data, id: nil)
    subscription.push(Boto::PubSub::Message.new(channel: "c", event:, data:, id:))
  end

  def test_relay_emits_declared_events_and_skips_undeclared_ones
    test_rig = rig
    sub = subscription
    push(sub, :status, { "status" => "ok" }, id: 1)
    push(sub, :other, {}, id: 2)
    relay(test_rig, sub)

    assert_equal [{ "event" => "status", "data" => { "status" => "ok" }, "id" => 1 }], written(test_rig.frames)
    assert_nil test_rig.socket.reason
  end

  def test_relay_skips_ids_at_or_below_after
    test_rig = rig
    sub = subscription
    push(sub, :status, { "status" => "a" }, id: 1)
    push(sub, :status, { "status" => "b" }, id: 3)
    relay(test_rig, sub, after: 2)

    assert_equal ["b"], written(test_rig.frames).map { |frame| frame["data"]["status"] }
  end

  def test_relay_overflow_closes_with_try_again_later
    test_rig = rig
    relay(test_rig, subscription, reason: :overflow)

    assert_equal [1013], test_rig.frames.closes
    assert_equal :overflow, test_rig.socket.reason
    assert_includes test_rig.observer.calls, [:overflow, ROUTE]
  end

  def test_relay_pubsub_failure_closes_with_try_again_later
    %i[pubsub unavailable].each do |reason|
      test_rig = rig
      relay(test_rig, subscription, reason:)

      assert_equal [1013], test_rig.frames.closes
      assert_equal :pubsub, test_rig.socket.reason
    end
  end

  def test_relay_shutdown_closes_with_going_away
    %i[shutdown draining].each do |reason|
      test_rig = rig
      relay(test_rig, subscription, reason:)

      assert_equal [1001], test_rig.frames.closes
      assert_equal :shutdown, test_rig.socket.reason
    end
  end

  def test_relay_other_reasons_only_end_the_relay
    test_rig = rig
    relay(test_rig, subscription, reason: :closed)

    assert_nil test_rig.socket.reason
    assert_empty test_rig.frames.closes
  end

  def test_relay_error_closes_with_internal_error_and_keeps_the_failure
    test_rig = rig
    sub = subscription
    push(sub, :status, { "status" => 1 })
    relay(test_rig, sub)

    assert_equal [1011], test_rig.frames.closes
    assert_equal :error, test_rig.socket.reason
    assert_kind_of Boto::Types::Invalid, test_rig.socket.failure
  end

  def test_heartbeat_pings_an_open_socket
    test_rig = rig
    test_rig.socket.heartbeat

    assert_equal 1, test_rig.frames.pings
    assert_nil test_rig.socket.reason
  end

  def test_heartbeat_after_the_deadline_closes_with_max_duration_and_no_ping
    now = 5.0
    test_rig = rig(clock: -> { now }, deadline: 5.0)
    test_rig.socket.heartbeat

    assert_equal [1001], test_rig.frames.closes
    assert_equal :max_duration, test_rig.socket.reason
    assert_equal 0, test_rig.frames.pings
  end

  def test_heartbeat_to_a_gone_client_closes_as_client
    test_rig = rig(write_result: false)
    test_rig.socket.heartbeat

    assert_equal :client, test_rig.socket.reason
    assert_includes test_rig.observer.calls, [:write_failed, ROUTE]
  end

  def test_heartbeat_on_a_closed_socket_does_nothing
    test_rig = rig
    test_rig.socket.close
    test_rig.socket.heartbeat

    assert_equal 0, test_rig.frames.pings
  end

  def test_relay_ends_quietly_when_the_socket_is_already_closed
    test_rig = rig
    test_rig.socket.close
    sub = subscription
    push(sub, :status, { "status" => "ok" })
    relay(test_rig, sub)

    assert_nil test_rig.socket.failure
    assert_equal [1000], test_rig.frames.closes
  end
end
