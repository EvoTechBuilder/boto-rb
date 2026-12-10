# frozen_string_literal: true

require "test_helper"

class KitchenLogoutCreateTest < Minitest::Test
  def test_logout_ends_the_session
    user = new_user
    login = sign_in(user.email)
    page = http(:get, "/login", cookie: cookie_of(login), accept: "text/html")

    response = http(:post, "/logout", cookie: cookie_of(login), csrf: csrf_of(page))

    assert_equal [303, "/login"], [response.status, response.headers["location"]]
    assert_equal 401, http(:get, "/me", cookie: cookie_of(response)).status
  end
end
