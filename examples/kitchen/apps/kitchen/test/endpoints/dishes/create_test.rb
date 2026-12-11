# frozen_string_literal: true

require "test_helper"

class KitchenDishesCreateTest < Minitest::Test
  DISH = { name: "Moqueca", station: "grill", price: "64.90", prep_minutes: 30 }.freeze

  def test_a_cook_adds_a_dish_to_the_menu
    cookie, csrf = session_for(new_user(role: "cook"))

    response = post_dish(cookie, csrf, DISH)

    assert_equal 201, response.status, response.body
    dish = json(response)
    assert_equal ["Moqueca", "grill", 30], dish.values_at("name", "station", "prep_minutes")
    assert_equal BigDecimal("64.90"), Kitchen::DishRepository.find(dish["id"]).price
  end

  def test_a_waiter_cannot_add_a_dish
    cookie, csrf = session_for(new_user)

    assert_equal 403, post_dish(cookie, csrf, DISH).status
  end

  def test_a_station_the_board_does_not_have_is_422_on_that_field
    cookie, csrf = session_for(new_user(role: "cook"))

    response = post_dish(cookie, csrf, DISH.merge(station: "pastry"))

    assert_equal 422, response.status
    assert_includes json(response)["errors"].map { _1["param"] }, "station"
  end

  def test_a_price_with_three_decimal_places_is_422_and_adds_nothing
    cookie, csrf = session_for(new_user(role: "cook"))
    before = Kitchen::DishRepository.count

    response = post_dish(cookie, csrf, DISH.merge(price: "64.905"))

    assert_equal [422, before], [response.status, Kitchen::DishRepository.count]
  end

  private

  def post_dish(cookie, csrf, dish) = http(:post, "/dishes", body: dish, cookie:, csrf:)
end
