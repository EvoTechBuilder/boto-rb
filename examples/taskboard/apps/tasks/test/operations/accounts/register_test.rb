# frozen_string_literal: true

require "test_helper"

class Tasks::Accounts::RegisterTest < Minitest::Test
  def input(email)
    Tasks::RegisterInputSchema.coerce("name" => "Ana", "email" => email, "password" => PASSWORD)
  end

  def test_creates_the_account_with_a_hashed_password
    result = Tasks::Accounts::Register.call(input("new@example.test"))

    assert_predicate result, :success?
    refute_equal PASSWORD, result.value.password_digest
    assert Boto::Security::Password.verify(PASSWORD, result.value.password_digest)
    refute result.value.demo
  end

  def test_fails_when_the_email_is_taken
    account = new_account

    result = Tasks::Accounts::Register.call(input(account.email))

    assert_equal :email_taken, result.failure.code
  end
end
