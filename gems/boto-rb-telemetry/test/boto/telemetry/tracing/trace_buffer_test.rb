# frozen_string_literal: true

require "test_helper"

class TraceBufferTest < Minitest::Test
  TraceBuffer = Boto::Telemetry::Tracing::TraceBuffer

  def test_keeps_traces_up_to_the_limit_and_counts_the_rest
    buffer = TraceBuffer.new(limit: 2)
    3.times { |index| buffer.push(index) }

    assert_equal [0, 1], buffer.drain
    assert_equal 1, buffer.take_dropped
  end

  def test_drain_empties_the_buffer
    buffer = TraceBuffer.new(limit: 2)
    buffer.push(:a)
    buffer.drain

    assert_empty buffer.drain
  end

  def test_take_dropped_zeroes_the_count
    buffer = TraceBuffer.new(limit: 1)
    2.times { buffer.push(:a) }

    assert_equal 1, buffer.take_dropped
    assert_equal 0, buffer.take_dropped
  end

  def test_default_limit_is_one_hundred
    buffer = TraceBuffer.new
    101.times { buffer.push(:a) }

    assert_equal 100, buffer.drain.size
    assert_equal 1, buffer.take_dropped
  end
end
