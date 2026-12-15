# frozen_string_literal: true

require "test_helper"

class MenuAdvanceOrderTest < Minitest::Test
  def advance(status, role: "cook") = Menu::AdvanceOrder.call(status:, role:)

  def test_the_cook_moves_each_status_one_step_forward
    assert_equal "preparing", advance("received").value
    assert_equal "ready", advance("preparing").value
    assert_equal "delivered", advance("ready").value
  end

  def test_the_waiter_cannot_advance_an_order
    result = advance("received", role: "waiter")

    assert_predicate result, :failure?
    assert_equal :forbidden, result.failure.code
  end

  def test_a_delivered_order_does_not_advance
    assert_equal :final_status, advance("delivered").failure.code
  end

  def test_an_unknown_status_fails
    assert_equal :unknown_status, advance("cancelled").failure.code
  end
end
