# frozen_string_literal: true

require "test_helper"
require_relative "../../support/view_invoker"

class KitchenOrdersShowViewTest < Minitest::Test
  ORDER = {
    id: 7, code: "AB12CD", table_number: 4, status: "ready", total: BigDecimal("25"), placed_at: Time.now,
    items: [{ dish_id: 1, name: "Carne", station: "grill", quantity: 2, unit_price: BigDecimal("12.50") }]
  }.freeze

  def test_mount_shows_the_code_the_status_the_items_and_the_total
    view = Kitchen::Views::Orders::Show.build(ORDER, params: { id: 7 })

    html = Boto::Component.render(view)

    assert_includes html, "AB12CD"
    assert_includes html, "Pronto"
    assert_includes html, "2 × Carne"
    assert_includes html, "25,00"
    assert_includes html, 'href="/orders/new"'
  end

  def test_the_page_subscribes_to_the_channel_of_its_order
    view = Kitchen::Views::Orders::Show.build(ORDER, params: { id: 7 })

    assert_equal ["order:7"], view.channels
  end

  def test_copy_code_sends_the_code_to_the_clipboard
    invoker = KitchenViewInvoker.new
    view = Kitchen::Views::Orders::Show.build(ORDER, params: { id: 7 }, invoker:)

    view.copy_code

    assert_equal [["copy", "AB12CD"]], invoker.browser.commands
  end
end
