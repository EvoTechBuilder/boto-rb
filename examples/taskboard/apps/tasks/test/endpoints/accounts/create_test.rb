# frozen_string_literal: true

require "test_helper"

class Tasks::Accounts::CreateTest < Minitest::Test
  def register(email)
    http(:post, "/accounts", body: { name: "Ana", email:, password: PASSWORD })
  end

  def test_registers_without_a_token_and_hides_the_password
    response = register("ana-#{SecureRandom.hex(4)}@example.test")

    assert_equal 200, response.status
    refute json(response).key?("password_digest")
  end

  def test_a_repeated_email_is_422
    email = "ana-#{SecureRandom.hex(4)}@example.test"
    register(email)

    assert_equal 422, register(email).status
  end

  def test_the_same_email_in_capitals_is_422
    email = "ana-#{SecureRandom.hex(4)}@example.test"
    register(email)

    assert_equal 422, register(email.upcase).status
  end
end
