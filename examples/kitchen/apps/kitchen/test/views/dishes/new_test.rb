# frozen_string_literal: true

require "test_helper"
require_relative "../../support/view_invoker"

class KitchenDishesNewViewTest < Minitest::Test
  MENU = [{ id: 1, name: "Carne", station: "grill", price: BigDecimal("12.50"), prep_minutes: 15 }].freeze
  CREATED = { id: 2, name: "Suco", station: "drinks", price: BigDecimal("6.00"), prep_minutes: 2 }.freeze

  def test_the_form_has_a_field_of_each_type_with_the_schema_limits
    html = Boto::Component.render(Kitchen::Views::Dishes::New.build({ dishes: MENU }))

    assert_includes html, 'id="dish_name"'
    assert_includes html, 'maxlength="120"'
    assert_match(/<select[^>]*id="dish_station"/, html)
    assert_includes html, '<option value="drinks">drinks</option>'
    assert_match(/id="dish_price"[^>]*step="0.01"|step="0.01"[^>]*id="dish_price"/, html)
    assert_includes html, 'max="240"'
    assert_includes html, "Carne"
  end

  def test_save_adds_the_dish_to_the_list_and_clears_the_form
    invoker = KitchenViewInvoker.new(CREATED)
    view = Kitchen::Views::Dishes::New.build({ dishes: MENU }, invoker:)
    view.name = "Suco"
    view.station = "drinks"

    view.save

    klass, params = invoker.calls.first
    assert_equal [Kitchen::Dishes::Create, "Suco"], [klass, params[:body]["name"]]
    assert_equal %w[Carne Suco], view.dishes.map(&:name)
    assert_equal [nil, nil], [view.name, view.station]
    assert_equal [["focus", "#dish_name"]], invoker.browser.commands
  end

  def test_save_with_a_422_on_the_price_keeps_the_form_and_puts_the_message_next_to_the_field
    error = Boto::Error::Unprocessable.new([{ param: "price", message: "must have at most 2 decimal places" }])
    invoker = KitchenViewInvoker.new(error:)
    view = Kitchen::Views::Dishes::New.build({ dishes: MENU }, invoker:)
    view.name = "Suco"

    view.save

    assert_equal ["must have at most 2 decimal places", "Suco"], [view.price_error, view.name]
    assert_equal [["focus", "#dish_price"]], invoker.browser.commands
    assert_equal ["Carne"], view.dishes.map(&:name)
  end
end
