# frozen_string_literal: true

require "test_helper"

class KitchenClockHelperTest < Minitest::Test
  def clock = Object.new.extend(Kitchen::Helpers::Clock)

  def test_waiting_shows_the_minutes
    assert_equal "2 min", clock.waiting(2)
  end
end
