# frozen_string_literal: true

require "test_helper"
require "support/fake_invoker"

class KitchenOrderCardComponentTest < Minitest::Test
  # A stale status: the endpoint answers 409 and the card shows the order as it is now.
  class StaleStatus < Boto::Error
    STATUS = 409
  end

  ORDER = {
    id: 7, code: "A1B2C3", table_number: 4, status: "received", total: BigDecimal("25.00"),
    placed_at: Time.now - 150,
    items: [{ dish_id: 1, name: "Carne", station: "grill", quantity: 2, unit_price: BigDecimal("12.50") }]
  }.freeze

  def card(answers = { Kitchen::Orders::Show => ORDER })
    @invoker = FakeInvoker.new(answers)
    Kitchen::Components::OrderCard.build(order_id: 7, invoker: @invoker)
  end

  def event(status) = Boto::View::Event.from("type" => "click", "target" => { "data" => { "status" => status } })

  def test_renders_the_table_items_status_and_the_wait
    html = Boto::Component.render(card)

    assert_includes html, "Mesa 4"
    assert_includes html, "A1B2C3"
    assert_includes html, "2 × Carne"
    assert_includes html, "Recebido"
    # The wait is a server block of its own, so the word and the minutes do not sit in one run of text.
    assert_includes html, "esperando"
    assert_includes html, "2 min"
    assert_includes html, 'data-status="received"'
  end

  def test_the_wait_is_counted_in_whole_minutes
    assert_equal 2, card.waited_minutes
    assert_equal 0, card(Kitchen::Orders::Show => ORDER.merge(placed_at: Time.now - 59)).waited_minutes
  end

  def test_a_delivered_order_has_no_advance_button
    delivered = card(Kitchen::Orders::Show => ORDER.merge(status: "delivered"))

    refute_includes Boto::Component.render(delivered), "Avançar"
  end

  def test_advance_sends_the_status_the_cook_saw_and_emits_advanced
    advanced = ORDER.merge(status: "preparing")
    component = card(Kitchen::Orders::Show => ORDER, Kitchen::Orders::Advance => advanced)

    component.advance(event("received"))

    assert_equal "preparing", component.order.status
    assert_equal [{ name: :advanced, data: { id: 7 } }], component.events
    assert_equal [Kitchen::Orders::Advance, { id: 7, body: { from: "received" } }], @invoker.calls.last
  end

  def test_a_stale_status_reloads_the_order_and_shows_the_reason
    answers = { Kitchen::Orders::Show => ORDER.merge(status: "ready"),
                Kitchen::Orders::Advance => StaleStatus.new("the order is already ready") }
    component = card(answers)

    component.advance(event("received"))

    assert_equal "ready", component.order.status
    assert_equal ["the order is already ready"], component.messages
    assert_empty component.events
  end
end
