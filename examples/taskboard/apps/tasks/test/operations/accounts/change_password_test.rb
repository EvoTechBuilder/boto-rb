# frozen_string_literal: true

require "test_helper"

class Tasks::Accounts::ChangePasswordTest < Minitest::Test
  NEW_PASSWORD = "a-brand-new-password"

  def input(current: PASSWORD)
    Tasks::PasswordChangeInputSchema.coerce("current_password" => current, "new_password" => NEW_PASSWORD)
  end

  def test_changes_the_password_of_a_common_account
    account = new_account

    result = Tasks::Accounts::ChangePassword.call(input, account_id: account.id)

    assert_predicate result, :success?
    assert Boto::Security::Password.verify(NEW_PASSWORD, Tasks::AccountRepository.find!(account.id).password_digest)
  end

  def test_refuses_a_demo_account
    account = new_account(demo: true)

    result = Tasks::Accounts::ChangePassword.call(input, account_id: account.id)

    assert_equal :demo_account, result.failure.code
  end

  def test_refuses_a_wrong_current_password
    account = new_account

    result = Tasks::Accounts::ChangePassword.call(input(current: "not-the-password"), account_id: account.id)

    assert_equal :wrong_password, result.failure.code
  end

  def test_fails_for_an_unknown_account
    result = Tasks::Accounts::ChangePassword.call(input, account_id: 0)

    assert_equal :unknown_account, result.failure.code
  end
end
