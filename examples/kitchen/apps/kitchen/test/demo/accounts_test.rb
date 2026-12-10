# frozen_string_literal: true

require "test_helper"

class KitchenDemoAccountsTest < Minitest::Test
  def test_the_demo_is_off_without_the_variable
    refute Kitchen::Demo::Accounts.enabled?({})
    assert_empty Kitchen::Demo::Accounts.listed({})
  end

  def test_the_demo_is_off_for_any_value_but_one
    refute Kitchen::Demo::Accounts.enabled?({ "BOTO_DEMO" => "0" })
    refute Kitchen::Demo::Accounts.enabled?({ "BOTO_DEMO" => "true" })
  end

  def test_the_demo_is_on_with_one
    assert Kitchen::Demo::Accounts.enabled?({ "BOTO_DEMO" => "1" })
    assert_equal %w[waiter cook], Kitchen::Demo::Accounts.listed({ "BOTO_DEMO" => "1" }).map { _1[:role] }
  end
end
