# frozen_string_literal: true

require "test_helper"

class KitchenClockHelperTest < Minitest::Test
  def clock = Object.new.extend(Kitchen::Helpers::Clock)

  def test_waiting_counts_whole_minutes
    assert_equal "2 min", clock.waiting(150)
  end

  def test_less_than_a_minute_is_zero_minutes
    assert_equal "0 min", clock.waiting(59)
  end
end
