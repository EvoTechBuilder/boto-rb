# frozen_string_literal: true

require "test_helper"

class Tasks::Demo::AccountsTest < Minitest::Test
  def test_enabled_only_with_boto_demo_one
    assert Tasks::Demo::Accounts.enabled?({ "BOTO_DEMO" => "1" })
    refute Tasks::Demo::Accounts.enabled?({ "BOTO_DEMO" => "0" })
    refute Tasks::Demo::Accounts.enabled?({})
  end

  def test_lists_one_board_member_account
    assert_equal ["board member"], Tasks::Demo::Accounts.all.map { _1[:role] }
  end
end
