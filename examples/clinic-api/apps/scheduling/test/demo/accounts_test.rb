# frozen_string_literal: true

require "test_helper"

class Scheduling::Demo::AccountsTest < Minitest::Test
  def test_enabled_only_with_boto_demo_one
    assert Scheduling::Demo::Accounts.enabled?({ "BOTO_DEMO" => "1" })
    refute Scheduling::Demo::Accounts.enabled?({ "BOTO_DEMO" => "0" })
    refute Scheduling::Demo::Accounts.enabled?({})
  end

  def test_lists_one_partner_key_and_one_administrator
    assert_equal %w[administrator partner], Scheduling::Demo::Accounts.all.map { _1[:role] }.sort
  end
end
