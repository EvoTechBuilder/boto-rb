# frozen_string_literal: true

require "test_helper"

class KitchenOrdersCreateTest < Minitest::Test
  def setup
    @dish = new_dish(price: BigDecimal("12.50"))
  end

  def test_a_waiter_places_an_order_at_the_dish_price
    cookie, csrf = session_for(new_user)

    response = post_order(cookie, csrf, [{ dish_id: @dish.id, quantity: 2 }])

    assert_equal 201, response.status, response.body
    order = json(response)
    assert_equal BigDecimal("25"), BigDecimal(order["total"])
    assert_equal ["received", 1], [order["status"], order["items"].size]
    assert_equal ["Carne", 2], order["items"].first.values_at("name", "quantity")
  end

  def test_the_order_has_a_six_character_code
    cookie, csrf = session_for(new_user)

    order = json(post_order(cookie, csrf, [{ dish_id: @dish.id, quantity: 1 }]))

    assert_match(/\A[A-Z0-9]{6}\z/, order["code"])
  end

  def test_a_cook_cannot_place_an_order
    cookie, csrf = session_for(new_user(role: "cook"))

    assert_equal 403, post_order(cookie, csrf, [{ dish_id: @dish.id, quantity: 1 }]).status
  end

  def test_a_request_without_a_session_is_401
    page = http(:get, "/login", accept: "text/html")

    response = post_order(cookie_of(page), csrf_of(page), [{ dish_id: @dish.id, quantity: 1 }])

    assert_equal 401, response.status
  end

  def test_an_order_without_items_is_422
    cookie, csrf = session_for(new_user)

    assert_equal 422, post_order(cookie, csrf, []).status
  end

  def test_an_unknown_dish_is_422_and_places_nothing
    cookie, csrf = session_for(new_user)
    before = Kitchen::OrderRepository.count

    response = post_order(cookie, csrf, [{ dish_id: @dish.id + 1000, quantity: 1 }])

    assert_equal [422, before], [response.status, Kitchen::OrderRepository.count]
  end

  def test_a_quantity_below_one_is_422
    cookie, csrf = session_for(new_user)

    assert_equal 422, post_order(cookie, csrf, [{ dish_id: @dish.id, quantity: 0 }]).status
  end

  private

  def post_order(cookie, csrf, items)
    http(:post, "/orders", body: { table_number: 4, items: }, cookie:, csrf:)
  end
end
