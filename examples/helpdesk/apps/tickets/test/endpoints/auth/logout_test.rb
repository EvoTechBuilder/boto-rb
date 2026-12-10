# frozen_string_literal: true

require "test_helper"

class Tickets::Auth::LogoutTest < Minitest::Test
  def login_cookie(user = new_user)
    refresh_value(http(:post, "/auth/login", body: { email: user.email, password: PASSWORD }))
  end

  def refresh(cookie) = http(:post, "/auth/refresh", cookie:)

  def test_logout_answers_204_and_the_session_stops_refreshing
    cookie = login_cookie

    assert_equal 204, http(:post, "/auth/logout", cookie:).status
    assert_equal 401, refresh(cookie).status
  end

  def test_logout_without_a_cookie_is_204
    assert_equal 204, http(:post, "/auth/logout").status
  end

  def test_logout_clears_the_cookie
    cookie = refresh_set_cookie(http(:post, "/auth/logout", cookie: login_cookie))

    assert_includes cookie, "max-age=0"
  end

  def test_logout_after_a_rotation_ends_the_whole_family
    old = login_cookie
    new = refresh_value(refresh(old))

    http(:post, "/auth/logout", cookie: old)

    assert_equal 401, refresh(new).status
  end
end
