# frozen_string_literal: true

require "test_helper"

class KitchenOrdersAdvanceTest < Minitest::Test
  def setup
    @order = place_order(new_dish)
    @cook = session_for(new_user(role: "cook"))
  end

  def test_the_cook_moves_an_order_to_its_next_status
    response = advance(@order[:id], "received", @cook)

    assert_equal [200, "preparing"], [response.status, json(response)["status"]]
  end

  def test_a_waiter_cannot_advance_an_order
    waiter = session_for(new_user)

    assert_equal 403, advance(@order[:id], "received", waiter).status
  end

  def test_a_status_the_cook_no_longer_sees_is_a_conflict
    assert_equal 409, advance(@order[:id], "ready", @cook).status
  end

  def test_a_delivered_order_does_not_advance
    Kitchen::OrderRepository.update(@order[:id], status: "delivered")

    assert_equal 409, advance(@order[:id], "delivered", @cook).status
  end

  def test_an_unknown_order_is_404
    assert_equal 404, advance(999_999_999, "received", @cook).status
  end

  private

  def advance(id, from, (cookie, csrf))
    http(:post, "/orders/#{id}/advance", body: { from: }, cookie:, csrf:)
  end
end
