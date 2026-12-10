# frozen_string_literal: true

require "test_helper"

class MenuOrderStatusTest < Minitest::Test
  def test_the_statuses_follow_the_kitchen_order
    assert_equal %w[received preparing ready delivered], Menu::OrderStatus::STATUSES
  end

  def test_next_of_returns_the_following_status_or_nil_at_the_end
    assert_equal "preparing", Menu::OrderStatus.next_of("received")
    assert_nil Menu::OrderStatus.next_of("delivered")
    assert_nil Menu::OrderStatus.next_of("unknown")
  end
end
