# frozen_string_literal: true

require "test_helper"

class Tasks::Me::Password::UpdateTest < Minitest::Test
  NEW_PASSWORD = "a-brand-new-password"

  def change(account, current: PASSWORD)
    http(:patch, "/me/password", account:, body: { current_password: current, new_password: NEW_PASSWORD })
  end

  def test_changes_the_password_of_a_common_account
    account = new_account

    response = change(account)

    assert_equal 204, response.status
    assert Boto::Security::Password.verify(NEW_PASSWORD, Tasks::AccountRepository.find!(account.id).password_digest)
  end

  def test_demo_account_is_422_with_a_reason
    account = new_account(demo: true)

    response = change(account)

    assert_equal 422, response.status
    assert_includes response.body, "demo accounts cannot change the password"
  end

  def test_wrong_current_password_is_422
    assert_equal 422, change(new_account, current: "not-the-password").status
  end

  def test_without_a_token_is_401
    response = http(:patch, "/me/password", body: { current_password: PASSWORD, new_password: NEW_PASSWORD })

    assert_equal 401, response.status
  end
end
