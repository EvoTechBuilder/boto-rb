# frozen_string_literal: true

require "test_helper"

class Tickets::Demo::AccountsTest < Minitest::Test
  def test_enabled_only_with_boto_demo_one
    assert Tickets::Demo::Accounts.enabled?({ "BOTO_DEMO" => "1" })
    refute Tickets::Demo::Accounts.enabled?({ "BOTO_DEMO" => "0" })
    refute Tickets::Demo::Accounts.enabled?({})
  end

  def test_lists_one_customer_and_one_agent
    assert_equal %w[agent customer], Tickets::Demo::Accounts.all.map { _1[:role] }.sort
  end
end
