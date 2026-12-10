# frozen_string_literal: true

require "test_helper"

class KitchenOrdersNewTest < Minitest::Test
  def test_the_waiter_gets_the_menu_by_station_then_name
    new_dish(name: "Carne", station: "grill")
    new_dish(name: "Salada", station: "cold")
    cookie, _csrf = session_for(new_user)

    names = json(http(:get, "/orders/new", cookie:))["dishes"].map { _1["name"] }

    assert_equal %w[Salada Carne], names & %w[Salada Carne]
  end

  def test_a_cook_cannot_open_the_new_order_page
    cookie, _csrf = session_for(new_user(role: "cook"))

    assert_equal 403, http(:get, "/orders/new", cookie:).status
  end
end
