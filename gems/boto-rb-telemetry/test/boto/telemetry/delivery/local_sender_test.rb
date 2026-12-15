# frozen_string_literal: true

require "test_helper"

class LocalSenderTest < Minitest::Test
  LONG_INTERVAL = 3600
  TICK_INTERVAL = 0.01
  WAIT = 2

  def setup
    @received = Thread::Queue.new
    @senders = []
  end

  def teardown
    @senders.each(&:stop)
  end

  def sender(interval: LONG_INTERVAL, transport: ->(batch) { @received << batch }, err: StringIO.new)
    Boto::Telemetry::Delivery::LocalSender.new(interval:, transport:, err:).tap { |built| @senders << built }
  end

  def test_flush_hands_the_built_batch_to_the_transport
    built = sender.start { { routes: [] } }
    built.flush

    assert_equal({ routes: [] }, @received.pop(timeout: WAIT))
  end

  def test_stop_sends_the_last_batch_and_ends_the_thread
    built = sender.start { :last }
    built.stop

    assert_equal :last, @received.pop(timeout: WAIT)
    refute_predicate built.thread, :alive?
  end

  def test_the_loop_delivers_on_its_interval
    built = sender(interval: TICK_INTERVAL).start { :tick }

    assert_equal :tick, @received.pop(timeout: WAIT)
    built.stop
  end

  def test_a_failing_transport_does_not_raise_and_returns_nil
    built = sender(transport: ->(_batch) { raise "gateway down" }).start { :batch }

    assert_nil built.flush
  end

  def test_a_failed_batch_is_reported_once_per_distinct_failure
    err = StringIO.new
    built = sender(transport: ->(_batch) { raise ArgumentError, "page sum must be a number" }, err:).start { :batch }

    2.times { built.flush }

    assert_equal "boto telemetry: a batch was not delivered (ArgumentError: page sum must be a number)\n", err.string
  end

  def test_stop_before_start_is_a_no_op
    built = sender

    assert_nil built.stop
  end
end
