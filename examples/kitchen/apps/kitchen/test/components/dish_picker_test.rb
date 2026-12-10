# frozen_string_literal: true

require "test_helper"

class KitchenDishPickerTest < Minitest::Test
  DISHES = [
    { id: 1, name: "Carne", station: "grill", price: BigDecimal("12.50"), prep_minutes: 15 },
    { id: 2, name: "Caipirinha", station: "bar", price: BigDecimal("18.00"), prep_minutes: 3 }
  ].freeze

  def test_the_dishes_are_grouped_by_station_with_their_price
    picker = Kitchen::Components::DishPicker.build(dishes: DISHES)

    html = Boto::Component.render(picker)

    assert_includes html, "grill"
    assert_includes html, "Carne"
    assert_includes html, "12,50"
    assert_includes html, "bar"
    assert_includes html, 'data-id="2"'
  end

  def test_it_takes_the_dish_instances_of_the_page
    dishes = DISHES.map { Kitchen::DishSchema.coerce(_1) }
    picker = Kitchen::Components::DishPicker.build(dishes:)

    html = Boto::Component.render(picker)

    assert_includes html, "Caipirinha"
    assert_includes html, "18,00"
  end

  def test_a_pick_emits_the_dish_id_to_the_page
    picker = Kitchen::Components::DishPicker.build(dishes: DISHES)
    event = Boto::View::Event.from("type" => "click", "target" => { "id" => "", "data" => { "id" => "2" } })

    picker.pick(event)

    assert_equal [{ name: :added, data: { dish_id: 2 } }], picker.events
  end
end
