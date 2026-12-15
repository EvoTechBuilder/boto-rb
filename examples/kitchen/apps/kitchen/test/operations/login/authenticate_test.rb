# frozen_string_literal: true

require "test_helper"

class KitchenLoginAuthenticateTest < Minitest::Test
  def authenticate(email, password = PASSWORD, demo_enabled: false)
    Kitchen::Login::Authenticate.call(login_input(email, password), demo_enabled:)
  end

  def test_opens_the_session_of_a_user
    user = new_user

    result = authenticate(user.email)

    assert_equal user.id, result.value.id
  end

  def test_the_email_is_matched_without_case_or_spaces
    user = new_user

    assert_equal user.id, authenticate("  #{user.email.upcase} ").value.id
  end

  def test_fails_with_a_wrong_password
    user = new_user

    assert_equal :invalid_credentials, authenticate(user.email, "wrong-password").failure.code
  end

  def test_fails_for_an_unknown_email
    assert_equal :invalid_credentials, authenticate("nobody@example.test").failure.code
  end

  def test_refuses_a_demo_user_while_the_demo_is_off
    user = new_user(demo: true)

    assert_equal :invalid_credentials, authenticate(user.email, demo_enabled: false).failure.code
  end

  def test_opens_a_demo_user_while_the_demo_is_on
    user = new_user(demo: true)

    assert_predicate authenticate(user.email, demo_enabled: true), :success?
  end
end
