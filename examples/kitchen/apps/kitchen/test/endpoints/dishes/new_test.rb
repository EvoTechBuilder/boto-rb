# frozen_string_literal: true

require "test_helper"

class KitchenDishesNewTest < Minitest::Test
  def test_the_cook_gets_the_menu_by_station_then_name
    new_dish(name: "Carne", station: "grill")
    new_dish(name: "Salada", station: "cold")
    cookie, _csrf = session_for(new_user(role: "cook"))

    names = json(http(:get, "/dishes/new", cookie:))["dishes"].map { _1["name"] }

    assert_equal %w[Salada Carne], names & %w[Salada Carne]
  end

  def test_a_waiter_cannot_open_the_menu_page
    cookie, _csrf = session_for(new_user)

    assert_equal 403, http(:get, "/dishes/new", cookie:).status
  end
end
