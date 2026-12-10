# frozen_string_literal: true

require "test_helper"

class Scheduling::Admin::Sessions::CreateTest < Minitest::Test
  def login(email, password = PASSWORD)
    http(:post, "/admin/sessions", body: { email:, password: }, key: nil)
  end

  def test_login_returns_a_token_and_its_lifetime
    admin = new_administrator

    response = login(admin.email)

    assert_equal 200, response.status
    assert_equal 3600, json(response)["expires_in"]
    assert json(response)["token"]
  end

  def test_the_token_opens_the_admin_routes
    admin = new_administrator
    token = json(login(admin.email))["token"]

    response = http(:get, "/admin/partners", key: nil, token:)

    assert_equal 200, response.status
  end

  def test_a_wrong_password_is_401
    admin = new_administrator

    assert_equal 401, login(admin.email, "wrong-password").status
  end

  def test_an_unknown_email_is_401_like_a_wrong_password
    assert_equal 401, login("nobody-#{SecureRandom.hex(4)}@example.test").status
  end

  def test_the_email_matches_without_case_or_spaces
    admin = new_administrator

    assert_equal 200, login(" #{admin.email.upcase} ").status
  end

  def test_a_demo_administrator_signs_in_while_the_demo_is_on
    admin = new_administrator(demo: true)

    assert_equal 200, login(admin.email).status
  end

  def test_the_sixth_attempt_per_email_in_a_minute_is_429
    admin = new_administrator

    5.times { assert_equal 401, login(admin.email, "wrong-password").status }

    assert_equal 429, login(admin.email, "wrong-password").status
  end
end
