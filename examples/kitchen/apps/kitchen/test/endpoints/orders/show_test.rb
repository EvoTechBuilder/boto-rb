# frozen_string_literal: true

require "test_helper"

class KitchenOrdersShowTest < Minitest::Test
  def test_any_signed_in_user_reads_an_order
    order = place_order(new_dish)
    cookie, _csrf = session_for(new_user(role: "cook"))

    response = http(:get, "/orders/#{order[:id]}", cookie:)

    assert_equal [200, order[:code]], [response.status, json(response)["code"]]
  end

  # The line keeps the price of the day it was placed: a later change of the dish does not move the total.
  def test_the_total_keeps_the_price_the_order_was_placed_at
    dish = new_dish(price: BigDecimal("12.50"))
    order = place_order(dish, quantity: 2)
    Kitchen::DishRepository.update(dish.id, price: BigDecimal("99"))
    cookie, _csrf = session_for(new_user)

    total = BigDecimal(json(http(:get, "/orders/#{order[:id]}", cookie:))["total"])

    assert_equal BigDecimal("25"), total
  end

  def test_an_unknown_order_is_404
    cookie, _csrf = session_for(new_user)

    assert_equal 404, http(:get, "/orders/999999999", cookie:).status
  end

  def test_without_a_session_the_order_is_401
    order = place_order(new_dish)

    assert_equal 401, http(:get, "/orders/#{order[:id]}").status
  end
end
