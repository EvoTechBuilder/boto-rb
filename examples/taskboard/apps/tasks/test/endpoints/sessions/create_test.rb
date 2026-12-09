# frozen_string_literal: true

require "test_helper"

class Tasks::Sessions::CreateTest < Minitest::Test
  def login(email, password = PASSWORD)
    http(:post, "/sessions", body: { email:, password: })
  end

  def test_login_returns_a_token_and_its_lifetime
    account = new_account

    response = login(account.email)

    assert_equal 200, response.status
    assert_equal 900, json(response)["expires_in"]
    assert json(response)["token"]
  end

  def test_wrong_password_is_401
    account = new_account

    assert_equal 401, login(account.email, "wrong-password").status
  end

  def test_the_email_matches_without_case_or_spaces
    account = new_account

    assert_equal 200, login(" #{account.email.upcase} ").status
  end

  def test_an_unknown_email_is_401_like_a_wrong_password
    assert_equal 401, login("nobody-#{SecureRandom.hex(4)}@example.test").status
  end

  def test_demo_account_signs_in_while_the_demo_is_on
    account = new_account(demo: true)

    assert_equal 200, login(account.email).status
  end

  def test_the_fifth_attempt_per_email_in_a_minute_is_429
    account = new_account

    5.times { assert_equal 401, login(account.email, "wrong-password").status }

    assert_equal 429, login(account.email, "wrong-password").status
  end
end
