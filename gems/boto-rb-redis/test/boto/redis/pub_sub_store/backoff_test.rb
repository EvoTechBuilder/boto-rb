# frozen_string_literal: true

require "test_helper"

class Boto::Redis::PubSubStore::BackoffTest < Minitest::Test
  Backoff = Boto::Redis::PubSubStore::Backoff

  def test_delay_doubles_from_the_initial_value_up_to_the_max
    backoff = Backoff.new(initial: 0.1, max: 0.5)

    assert_equal [0.1, 0.2, 0.4, 0.5, 0.5], Array.new(5) { backoff.next_delay }
  end

  def test_defaults_start_at_the_initial_delay_and_cap_at_the_max
    backoff = Backoff.new

    assert_equal Backoff::INITIAL_DELAY, backoff.next_delay
    assert_equal Backoff::MAX_DELAY, Array.new(10) { backoff.next_delay }.last
  end

  def test_reset_starts_the_sequence_again
    backoff = Backoff.new(initial: 0.1, max: 5)
    3.times { backoff.next_delay }

    backoff.reset

    assert_in_delta(0.1, backoff.next_delay)
  end

  def test_rejects_a_zero_or_negative_delay
    assert_raises(ArgumentError) { Backoff.new(initial: 0) }
    assert_raises(ArgumentError) { Backoff.new(max: -1) }
  end
end
