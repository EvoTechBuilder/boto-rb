# frozen_string_literal: true

require "test_helper"
require_relative "../../support/view_invoker"

class KitchenOrdersNewViewTest < Minitest::Test
  DISHES = [
    { id: 1, name: "Carne", station: "grill", price: BigDecimal("12.50"), prep_minutes: 15 },
    { id: 2, name: "Suco", station: "bar", price: BigDecimal("4.00"), prep_minutes: 2 }
  ].freeze
  CREATED = { id: 7, code: "AB12CD", table_number: 4, status: "received", total: BigDecimal("29"), placed_at: Time.now,
              items: [] }.freeze

  def test_mount_shows_the_menu_and_an_empty_draft
    view = Kitchen::Views::Orders::New.build({ dishes: DISHES })

    html = Boto::Component.render(view)

    assert_includes html, "Carne"
    assert_includes html, 'id="order_table_number"'
    assert_includes html, 'type="number"'
    assert_includes html, "Nenhum prato escolhido"
    assert_includes html, "Enviar para a cozinha"
  end

  def test_add_puts_a_dish_in_the_draft_and_adds_one_when_it_is_there_already
    view = Kitchen::Views::Orders::New.build({ dishes: DISHES })

    view.add(dish_id: 1)
    view.add(dish_id: 1)

    assert_equal [[1, 2]], view.lines.map { [_1.dish_id, _1.quantity] }
  end

  def test_add_ignores_a_dish_that_is_not_on_the_menu
    view = Kitchen::Views::Orders::New.build({ dishes: DISHES })

    view.add(dish_id: 99)

    assert_empty view.lines
  end

  def test_remove_drops_the_line_of_the_dish_its_button_names
    view = Kitchen::Views::Orders::New.build({ dishes: DISHES })
    view.add(dish_id: 1)
    view.add(dish_id: 2)

    view.remove(Boto::View::Event.from("type" => "click", "target" => { "id" => "", "data" => { "id" => "1" } }))

    assert_equal [2], view.lines.map(&:dish_id)
  end

  def test_total_is_the_price_times_the_quantity_of_each_line
    view = Kitchen::Views::Orders::New.build({ dishes: DISHES })
    view.add(dish_id: 1)
    view.add(dish_id: 1)
    view.add(dish_id: 2)

    assert_equal BigDecimal("29"), view.total
    assert_includes Boto::Component.render(view), "29,00"
  end

  def test_place_sends_the_draft_and_navigates_to_the_order
    invoker = KitchenViewInvoker.new(CREATED)
    view = Kitchen::Views::Orders::New.build({ dishes: DISHES }, invoker:)
    view.table_number = 4
    view.add(dish_id: 1)

    view.place

    klass, params = invoker.calls.first
    assert_equal Kitchen::Orders::Create, klass
    # The form sends the body as the browser would, keyed by the schema's names; the endpoint coerces it.
    assert_equal({ "table_number" => 4, "items" => [{ dish_id: 1, quantity: 1 }] }, params[:body])
    assert_equal [["navigate", "/orders/7"]], invoker.browser.commands
    assert_empty view.lines
    assert_nil view.table_number
  end

  def test_place_with_a_422_on_the_table_keeps_the_draft_and_focuses_the_table_field
    error = Boto::Error::Unprocessable.new([{ param: "table_number", message: "must be at least 1" }])
    invoker = KitchenViewInvoker.new(error:)
    view = Kitchen::Views::Orders::New.build({ dishes: DISHES }, invoker:)
    view.add(dish_id: 2)

    view.place

    assert_equal "must be at least 1", view.table_number_error
    assert_equal [2], view.lines.map(&:dish_id)
    assert_equal [["focus", "#order_table_number"]], invoker.browser.commands
    assert_includes Boto::Component.render(view), "must be at least 1"
  end

  def test_place_with_a_422_of_the_order_shows_it_above_the_form
    error = Boto::Error::Unprocessable.new([{ message: "an order needs at least one item" }])
    invoker = KitchenViewInvoker.new(error:)
    view = Kitchen::Views::Orders::New.build({ dishes: DISHES }, invoker:)
    view.table_number = 4

    view.place

    assert_equal ["an order needs at least one item"], view.order_errors
    assert_equal 4, view.table_number
    assert_includes Boto::Component.render(view), "an order needs at least one item"
  end
end
