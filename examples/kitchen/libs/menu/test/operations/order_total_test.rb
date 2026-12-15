# frozen_string_literal: true

require "test_helper"

class MenuOrderTotalTest < Minitest::Test
  def test_sums_the_lines_as_money_with_two_decimals
    lines = [{ price: BigDecimal("19.90"), quantity: 2 }, { price: BigDecimal("7.05"), quantity: 1 }]

    result = Menu::OrderTotal.call(lines)

    assert_predicate result, :success?
    assert_equal BigDecimal("46.85"), result.value
    assert_equal "46.85", result.value.to_s("F")
  end

  def test_rounds_to_the_cent
    result = Menu::OrderTotal.call([{ price: BigDecimal("0.333"), quantity: 1 }])

    assert_equal BigDecimal("0.33"), result.value
  end

  def test_an_empty_order_fails
    assert_equal :empty_order, Menu::OrderTotal.call([]).failure.code
  end

  def test_a_zero_quantity_or_a_negative_price_fails
    zero = [{ price: BigDecimal("5.00"), quantity: 0 }]
    negative = [{ price: BigDecimal("-1.00"), quantity: 1 }]

    assert_equal :invalid_line, Menu::OrderTotal.call(zero).failure.code
    assert_equal :invalid_line, Menu::OrderTotal.call(negative).failure.code
  end

  def test_a_float_price_is_refused
    assert_equal :invalid_line, Menu::OrderTotal.call([{ price: 5.0, quantity: 1 }]).failure.code
  end
end
