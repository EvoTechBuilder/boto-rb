# frozen_string_literal: true

require "test_helper"
require "async"
require "stringio"

class StreamTest < Minitest::Test
  ROUTE = "/events"
  FAR_DEADLINE = 1000.0
  HEARTBEAT = 15
  # Lets forward reach its wait before the sibling fiber acts.
  SIBLING_DELAY = 0.01
  STATUS = Class.new(Boto::Schema) { field :status, String }
  EVENTS = { status: STATUS }.freeze
  ENTRY = Struct.new(:route, :events).new(ROUTE, EVENTS)
  CLIENT = "client-1"

  class FakeIO
    attr_reader :text

    def initialize
      @text = +""
      @closed = false
    end

    def write(chunk)
      @text << chunk
      chunk.bytesize
    end

    def flush = nil

    def close = @closed = true

    def closed? = @closed
  end

  class RecordingObserver
    attr_reader :calls

    def initialize = @calls = []

    %i[opened rejected closed event_sent serialization_failed write_failed overflow failed].each do |hook|
      define_method(hook) { |*args| @calls << [hook, *args] }
    end

    def closed_calls = @calls.select { |call| call.first == :closed }
  end

  def registry = @registry ||= Boto::Stream::Registry.new(max_connections: 10, max_per_client: 10)

  def ticket = @ticket ||= registry.reserve(ROUTE, CLIENT)

  def subscription(queue_size: 10)
    Boto::PubSub::Subscription.new(channels: ["c"], queue_size:)
  end

  def build_stream(block, subscriptions: [], observer: RecordingObserver.new, error_output: StringIO.new)
    Boto::Stream.new(
      entry: ENTRY, block:, subscriptions:, ticket:, registry:,
      writer_options: {
        heartbeat: HEARTBEAT, deadline: FAR_DEADLINE, clock: -> { 0.0 }, observer:, error_output:
      }
    )
  end

  def channel_message(event, data) = Boto::PubSub::Message.new(channel: "c", event:, data:, id: nil)

  def test_normal_end_writes_retry_events_and_end_then_closes_io_and_releases_ticket
    io = FakeIO.new
    observer = RecordingObserver.new
    stream = build_stream(->(events) { events.emit(:status, { status: "ok" }) }, observer:)

    stream.call(io)

    assert io.text.start_with?("retry: 3000\n\n")
    assert_includes io.text, "event: status\ndata: {\"status\":\"ok\"}\n\n"
    assert io.text.end_with?(Boto::Stream::Format::END_EVENT)
    assert_predicate io, :closed?
    assert_equal 0, registry.count
    assert_equal [[:closed, ROUTE, :end, 0.0]], observer.closed_calls
  end

  def test_exception_in_block_writes_nothing_of_it_logs_once_and_closes_with_error
    io = FakeIO.new
    observer = RecordingObserver.new
    log = StringIO.new
    stream = build_stream(->(_events) { raise "database password leaked" }, observer:, error_output: log)

    stream.call(io)

    refute_includes io.text, "database password leaked"
    refute_includes io.text, "RuntimeError"
    assert_equal "stream #{ROUTE} failed: RuntimeError: database password leaked", log.string.lines.first.chomp
    assert_operator log.string.lines.size, :>, 1, "the backtrace follows the first line"
    failures = observer.calls.select { |call| call.first == :failed }
    assert_equal 1, failures.size
    assert_equal ROUTE, failures.first[1]
    assert_kind_of RuntimeError, failures.first[2]
    assert_equal [[:closed, ROUTE, :error, 0.0]], observer.closed_calls
    assert_predicate io, :closed?
    assert_equal 0, registry.count
  end

  def test_closed_raised_by_the_block_is_not_a_failure
    observer = RecordingObserver.new
    log = StringIO.new
    stream = build_stream(->(_events) { raise Boto::Stream::Closed, :client }, observer:, error_output: log)

    stream.call(FakeIO.new)

    assert_empty observer.calls.select { |call| call.first == :failed }
    assert_empty log.string
  end

  def test_close_before_call_releases_ticket_and_closes_subscriptions
    sub = subscription
    observer = RecordingObserver.new
    stream = build_stream(->(_events) {}, subscriptions: [sub], observer:)

    stream.close

    assert_predicate sub, :closed?
    assert_equal :end, sub.close_reason
    assert_equal 0, registry.count
    assert_empty observer.calls, "a stream that never opened is not reported"
  end

  # Falcon closes the body when the output ends (a drain closes the io), while the block may still be running.
  def test_close_during_call_keeps_the_slot_until_the_block_returns
    observer = RecordingObserver.new
    seen = nil
    stream = nil
    stream = build_stream(lambda { |_events|
      stream.close
      seen = registry.count
    }, observer:)

    stream.call(FakeIO.new)

    assert_equal 1, seen
    assert_equal 0, registry.count
    assert_equal [[:closed, ROUTE, :end, 0.0]], observer.closed_calls
  end

  def test_close_twice_notifies_the_observer_once
    observer = RecordingObserver.new
    stream = build_stream(->(_events) {}, observer:)
    stream.call(FakeIO.new)

    stream.close
    stream.close

    assert_equal 1, observer.closed_calls.size
  end

  def test_does_not_respond_to_each
    refute_respond_to build_stream(->(_events) {}), :each
  end

  def test_subscription_overflow_during_forward_closes_with_overflow
    sub = subscription(queue_size: 1)
    observer = RecordingObserver.new
    io = FakeIO.new
    stream = build_stream(->(events) { events.forward(sub) }, subscriptions: [sub], observer:)

    Sync do |task|
      task.async do
        sleep SIBLING_DELAY
        sub.push(channel_message(:status, { status: "a" }))
        sub.push(channel_message(:status, { status: "b" }))
      end
      stream.call(io)
    end

    assert_equal :overflow, sub.close_reason
    assert_equal [[:closed, ROUTE, :overflow, 0.0]], observer.closed_calls
    assert_predicate io, :closed?
  end

  def test_drain_while_forwarding_ends_the_stream_with_shutdown
    sub = subscription
    observer = RecordingObserver.new
    io = FakeIO.new
    stream = build_stream(->(events) { events.forward(sub) }, subscriptions: [sub], observer:)

    Sync do |task|
      streamer = task.async { stream.call(io) }
      sleep SIBLING_DELAY
      registry.drain!
      streamer.wait
    end

    assert_equal :shutdown, sub.close_reason
    assert_equal [[:closed, ROUTE, :shutdown, 0.0]], observer.closed_calls
    assert_predicate io, :closed?
    assert_equal 0, registry.count
  end
end
