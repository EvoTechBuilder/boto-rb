# frozen_string_literal: true

require "test_helper"

class HistogramTest < Minitest::Test
  def setup
    @histogram = Boto::Telemetry::Metrics::Histogram.new
  end

  def test_starts_empty_with_fifteen_buckets
    assert_predicate @histogram, :empty?
    assert_equal 0, @histogram.count
    assert_in_delta(0.0, @histogram.sum)
    assert_equal Array.new(15, 0), @histogram.buckets
  end

  def test_boundary_values_go_to_the_first_bucket_whose_limit_is_not_below_them
    @histogram.record(0.005)
    @histogram.record(0.0051)
    @histogram.record(10)
    @histogram.record(11)

    assert_equal 1, @histogram.buckets[0]
    assert_equal 1, @histogram.buckets[1]
    assert_equal 1, @histogram.buckets[13]
    assert_equal 1, @histogram.buckets[14]
  end

  def test_the_boundaries_can_be_given_and_the_buckets_follow_them
    histogram = Boto::Telemetry::Metrics::Histogram.new([0.1, 0.2])
    [0.1, 0.15, 0.3].each { |seconds| histogram.record(seconds) }

    assert_equal [1, 1, 1], histogram.buckets
  end

  def test_tiny_and_zero_durations_go_to_the_first_bucket
    @histogram.record(0)
    @histogram.record(0.001)

    assert_equal 2, @histogram.buckets[0]
  end

  def test_count_and_sum_accumulate
    @histogram.record(0.2)
    @histogram.record(0.3)

    refute_predicate @histogram, :empty?
    assert_equal 2, @histogram.count
    assert_in_delta 0.5, @histogram.sum
  end

  def test_reset_zeroes_in_place_without_new_arrays
    buckets = @histogram.buckets
    @histogram.record(1)
    @histogram.reset

    assert_predicate @histogram, :empty?
    assert_in_delta(0.0, @histogram.sum)
    assert_same buckets, @histogram.buckets
    assert_equal Array.new(15, 0), @histogram.buckets
  end

  def test_to_h_returns_a_copy_of_the_buckets
    @histogram.record(0.2)
    hash = @histogram.to_h
    hash[:buckets][0] = 99

    assert_equal({ count: 1, sum: 0.2, buckets: Array.new(15, 0).tap { |b| b[6] = 1 } }, @histogram.to_h)
    assert_equal 1, @histogram.count
  end

  def test_take_returns_the_totals_and_leaves_the_histogram_empty
    @histogram.record(0.2)
    taken = @histogram.take

    assert_equal 1, taken[:count]
    assert_predicate @histogram, :empty?
    assert_equal Array.new(15, 0), @histogram.buckets
  end

  # A record that lands after the copy is kept for the next take, not lost.
  def test_take_keeps_what_was_recorded_after_the_copy
    @histogram.record(0.2)
    snapshot = @histogram.to_h
    @histogram.define_singleton_method(:to_h) do
      record(0.003)
      snapshot
    end

    @histogram.take
    assert_equal 1, @histogram.count
    assert_equal 1, @histogram.buckets[0]
  end
end
