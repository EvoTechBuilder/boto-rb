# frozen_string_literal: true

require "test_helper"

class Tickets::Auth::LoginTest < Minitest::Test
  def login(email, password = PASSWORD)
    http(:post, "/auth/login", body: { email:, password: })
  end

  def test_login_returns_a_token_and_its_lifetime
    user = new_user

    response = login(user.email)

    assert_equal 200, response.status
    assert_equal 900, json(response)["expires_in"]
    assert json(response)["token"]
  end

  def test_the_token_carries_the_role_and_opens_the_tickets
    user = new_user(role: "agent")
    token = json(login(user.email))["token"]

    assert_equal 200, http(:get, "/queue", token:).status
  end

  def test_a_wrong_password_is_401
    assert_equal 401, login(new_user.email, "wrong-password").status
  end

  def test_an_unknown_email_is_401_like_a_wrong_password
    assert_equal 401, login("nobody-#{SecureRandom.hex(4)}@example.test").status
  end

  def test_the_email_matches_without_case_or_spaces
    user = new_user

    assert_equal 200, login(" #{user.email.upcase} ").status
  end

  def test_a_demo_account_is_refused_while_the_demo_is_off
    user = new_user(demo: true)
    input = Tickets::LoginInputSchema.coerce("email" => user.email, "password" => PASSWORD)
    result = Tickets::Sessions::Open.call(input, demo_enabled: false)

    assert_equal :invalid_credentials, result.failure.code
  end

  def test_the_sixth_attempt_per_email_in_a_minute_is_429
    user = new_user

    5.times { assert_equal 401, login(user.email, "wrong-password").status }

    assert_equal 429, login(user.email, "wrong-password").status
  end
end
