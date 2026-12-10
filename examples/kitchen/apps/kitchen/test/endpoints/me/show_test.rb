# frozen_string_literal: true

require "test_helper"

class KitchenMeShowTest < Minitest::Test
  def test_a_request_without_a_session_is_401
    assert_equal 401, http(:get, "/me").status
  end

  def test_a_session_with_a_garbage_cookie_is_401
    assert_equal 401, http(:get, "/me", cookie: "_kitchen_session=not-a-valid-cookie").status
  end
end
