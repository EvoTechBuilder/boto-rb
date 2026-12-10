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

  def test_the_refresh_token_comes_in_the_cookie_and_not_in_the_body
    response = login(new_user.email)
    token = refresh_value(response)

    refute_nil token
    refute_includes response.body, token
  end

  def test_the_refresh_cookie_has_its_attributes
    # Rack writes the attributes in lowercase, and the attribute names are not case-sensitive in a Set-Cookie.
    cookie = refresh_set_cookie(login(new_user.email)).downcase

    assert_includes cookie, "httponly"
    assert_includes cookie, "samesite=strict"
    assert_includes cookie, "path=/auth"
    assert_includes cookie, "secure"
    assert_includes cookie, "max-age=#{Tickets::Sessions::Lifetimes::REFRESH_SECONDS}"
  end

  def test_only_the_digest_of_the_refresh_token_is_stored
    token = refresh_value(login(new_user.email))

    assert Tickets::RefreshTokenRepository.find_by(:token_digest, Tickets::Sessions::TokenDigest.of(token))
    assert_nil Tickets::RefreshTokenRepository.find_by(:token_digest, token)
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
