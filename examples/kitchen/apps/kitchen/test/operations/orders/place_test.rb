# frozen_string_literal: true

require "test_helper"

class KitchenOrdersPlaceTest < Minitest::Test
  def test_the_total_is_the_sum_of_the_lines_at_their_prices
    grill = new_dish(price: BigDecimal("12.50"))
    drink = new_dish(name: "Suco", station: "drinks", price: BigDecimal("6.75"))

    order = Kitchen::Orders::Place.call(table_number: 2, items: [{ dish_id: grill.id, quantity: 2 },
                                                                 { dish_id: drink.id, quantity: 3 }]).value

    assert_equal [BigDecimal("45.25"), "received"], [order[:total], order[:status]]
  end

  def test_an_order_without_items_fails_as_invalid_and_places_nothing
    before = Kitchen::OrderRepository.count

    result = Kitchen::Orders::Place.call(table_number: 2, items: [])

    assert_equal [:invalid, before], [result.failure.code, Kitchen::OrderRepository.count]
  end

  def test_an_unknown_dish_fails_as_invalid_and_places_nothing
    before = Kitchen::OrderRepository.count
    dish = new_dish

    result = Kitchen::Orders::Place.call(table_number: 2, items: [{ dish_id: dish.id + 1000, quantity: 1 }])

    assert_equal [:invalid, before], [result.failure.code, Kitchen::OrderRepository.count]
  end
end
