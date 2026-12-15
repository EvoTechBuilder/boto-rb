# frozen_string_literal: true

require "test_helper"

class Domain::CheckBookingTest < Minitest::Test
  NOW = Time.utc(2030, 1, 1, 8)

  def check(starts_at, ends_at, busy: [], now: NOW)
    Domain::CheckBooking.call(starts_at:, ends_at:, busy:, now:)
  end

  def at(hour, minute = 0, second = 0) = Time.utc(2030, 1, 1, hour, minute, second)

  def busy(from, to) = Domain::Interval.new(starts_at: at(*from), ends_at: at(*to))

  def test_books_a_free_time
    result = check(at(12), at(13))

    assert_predicate result, :success?
    assert_equal at(12), result.value.starts_at
    assert_equal at(13), result.value.ends_at
  end

  def test_conflicts_when_a_busy_interval_covers_the_request
    result = check(at(12), at(13), busy: [busy([11], [14])])

    assert_equal :conflict, result.failure.code
  end

  def test_conflicts_on_a_partial_overlap_at_the_start
    result = check(at(12), at(13), busy: [busy([11, 30], [12, 30])])

    assert_equal :conflict, result.failure.code
  end

  def test_conflicts_on_a_partial_overlap_at_the_end
    result = check(at(12), at(13), busy: [busy([12, 30], [13, 30])])

    assert_equal :conflict, result.failure.code
  end

  def test_touching_intervals_do_not_conflict
    assert_predicate check(at(12), at(13), busy: [busy([11], [12])]), :success?
    assert_predicate check(at(12), at(13), busy: [busy([13], [14])]), :success?
  end

  def test_accepts_a_booking_exactly_at_the_minimum_notice
    assert_predicate check(at(10), at(11)), :success?
  end

  def test_rejects_a_booking_one_second_inside_the_minimum_notice
    result = check(at(9, 59, 59), at(11))

    assert_equal :too_soon, result.failure.code
  end
end
