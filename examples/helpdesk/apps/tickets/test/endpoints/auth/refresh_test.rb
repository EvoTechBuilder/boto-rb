# frozen_string_literal: true

require "test_helper"

class Tickets::Auth::RefreshTest < Minitest::Test
  def login_cookie(user = new_user)
    refresh_value(http(:post, "/auth/login", body: { email: user.email, password: PASSWORD }))
  end

  def refresh(cookie) = http(:post, "/auth/refresh", cookie:)

  def test_the_refresh_token_rotates_and_the_new_one_serves
    old = login_cookie

    response = refresh(old)
    new = refresh_value(response)

    assert_equal 200, response.status
    refute_equal old, new
    assert_equal 200, refresh(new).status
  end

  def test_a_rotated_token_is_401
    old = login_cookie
    refresh(old)

    assert_equal 401, refresh(old).status
  end

  def test_the_new_access_token_opens_the_api
    user = new_user
    token = json(refresh(login_cookie(user)))["token"]

    assert_equal 200, http(:get, "/tickets", token:).status
  end

  def test_reusing_a_token_revokes_the_whole_family
    old = login_cookie
    new = refresh_value(refresh(old))

    assert_equal 401, refresh(old).status
    assert_equal 401, refresh(new).status
  end

  def test_an_expired_token_is_401
    expired = stored_refresh(new_user, expires_at: Time.now - 1)

    assert_equal 401, refresh(expired).status
  end

  def test_an_unknown_token_is_401
    assert_equal 401, refresh("not-a-known-token").status
  end

  def test_a_request_without_the_cookie_is_401
    assert_equal 401, http(:post, "/auth/refresh").status
  end

  def test_the_renewed_cookie_keeps_its_attributes
    cookie = refresh_set_cookie(refresh(login_cookie)).downcase

    assert_includes cookie, "httponly"
    assert_includes cookie, "samesite=strict"
    assert_includes cookie, "path=/auth"
    assert_includes cookie, "secure"
  end
end
