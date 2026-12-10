# frozen_string_literal: true

require "test_helper"

class KitchenBoardIndexTest < Minitest::Test
  def test_the_cook_sees_the_orders_still_to_deliver_oldest_first
    dish = new_dish
    first = place_order(dish)
    second = place_order(dish)
    delivered = place_order(dish)
    Kitchen::OrderRepository.update(delivered[:id], status: "delivered")
    cookie, _csrf = session_for(new_user(role: "cook"))

    ids = json(http(:get, "/board", cookie:))["orders"].map { _1["id"] }

    assert_equal [first[:id], second[:id]], ids & [first[:id], second[:id], delivered[:id]]
    refute_includes ids, delivered[:id]
  end

  def test_the_board_offers_the_stations
    cookie, _csrf = session_for(new_user(role: "cook"))

    assert_equal %w[grill cold drinks], json(http(:get, "/board", cookie:))["stations"]
  end

  def test_a_waiter_cannot_open_the_board
    cookie, _csrf = session_for(new_user)

    assert_equal 403, http(:get, "/board", cookie:).status
  end
end
