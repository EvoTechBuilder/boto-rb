# frozen_string_literal: true

require "test_helper"

class Tasks::AccountRepositoryTest < Minitest::Test
  def test_finds_an_account_by_email
    account = new_account

    assert_equal account.id, Tasks::AccountRepository.find_by(:email, account.email).id
  end
end
