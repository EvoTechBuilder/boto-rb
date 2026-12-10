# frozen_string_literal: true

require "test_helper"

class KitchenHomeShowTest < Minitest::Test
  def test_the_cook_lands_on_the_board
    cookie, _csrf = session_for(new_user(role: "cook"))

    response = http(:get, "/", cookie:)

    assert_equal [303, "/board"], [response.status, response.headers["location"]]
  end

  def test_the_waiter_lands_on_a_new_order
    cookie, _csrf = session_for(new_user)

    response = http(:get, "/", cookie:)

    assert_equal [303, "/orders/new"], [response.status, response.headers["location"]]
  end

  def test_without_a_session_the_root_goes_to_the_login
    response = http(:get, "/")

    assert_equal [303, "/login"], [response.status, response.headers["location"]]
  end
end
