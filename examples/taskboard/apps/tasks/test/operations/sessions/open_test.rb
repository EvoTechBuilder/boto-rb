# frozen_string_literal: true

require "test_helper"

class Tasks::Sessions::OpenTest < Minitest::Test
  def input(email, password = PASSWORD)
    Tasks::LoginInputSchema.coerce("email" => email, "password" => password)
  end

  def test_opens_the_session_of_a_common_account
    account = new_account

    result = Tasks::Sessions::Open.call(input(account.email), demo_enabled: false)

    assert_equal account.id, result.value.id
  end

  def test_fails_with_a_wrong_password
    account = new_account

    result = Tasks::Sessions::Open.call(input(account.email, "wrong-password"), demo_enabled: false)

    assert_equal :invalid_credentials, result.failure.code
  end

  def test_fails_for_an_unknown_email
    result = Tasks::Sessions::Open.call(input("nobody@example.test"), demo_enabled: false)

    assert_equal :invalid_credentials, result.failure.code
  end

  def test_refuses_a_demo_account_while_the_demo_is_off
    account = new_account(demo: true)

    result = Tasks::Sessions::Open.call(input(account.email), demo_enabled: false)

    assert_equal :invalid_credentials, result.failure.code
  end

  def test_opens_a_demo_account_while_the_demo_is_on
    account = new_account(demo: true)

    result = Tasks::Sessions::Open.call(input(account.email), demo_enabled: true)

    assert_predicate result, :success?
  end
end
