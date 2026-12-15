# frozen_string_literal: true

require "test_helper"

class Scheduling::Admin::Sessions::OpenTest < Minitest::Test
  def input(email, password = PASSWORD)
    Scheduling::Admin::LoginInputSchema.coerce("email" => email, "password" => password)
  end

  def test_opens_the_session_of_an_administrator
    admin = new_administrator

    result = Scheduling::Admin::Sessions::Open.call(input(admin.email), demo_enabled: false)

    assert_equal admin.id, result.value.id
  end

  def test_fails_with_a_wrong_password
    admin = new_administrator

    result = Scheduling::Admin::Sessions::Open.call(input(admin.email, "wrong-password"), demo_enabled: false)

    assert_equal :invalid_credentials, result.failure.code
  end

  def test_fails_for_an_unknown_email
    result = Scheduling::Admin::Sessions::Open.call(input("nobody@example.test"), demo_enabled: false)

    assert_equal :invalid_credentials, result.failure.code
  end

  def test_refuses_a_demo_administrator_while_the_demo_is_off
    admin = new_administrator(demo: true)

    result = Scheduling::Admin::Sessions::Open.call(input(admin.email), demo_enabled: false)

    assert_equal :invalid_credentials, result.failure.code
  end

  def test_opens_a_demo_administrator_while_the_demo_is_on
    admin = new_administrator(demo: true)

    result = Scheduling::Admin::Sessions::Open.call(input(admin.email), demo_enabled: true)

    assert_predicate result, :success?
  end
end
