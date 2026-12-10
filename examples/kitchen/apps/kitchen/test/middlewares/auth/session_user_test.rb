# frozen_string_literal: true

require "test_helper"

class KitchenSessionUserTest < Minitest::Test
  def scheme = Kitchen::Middlewares::Auth::SessionUser.new

  def test_the_session_user_is_the_principal
    user = new_user(role: "cook")

    principal = scheme.call({ "rack.session" => { "user_id" => user.id } })

    assert_equal({ user_id: user.id, role: "cook" }, principal)
  end

  def test_no_session_is_no_principal
    assert_nil scheme.call({ "rack.session" => {} })
    assert_nil scheme.call({})
  end

  def test_a_session_of_a_deleted_user_is_no_principal
    assert_nil scheme.call({ "rack.session" => { "user_id" => 999_999 } })
  end
end
