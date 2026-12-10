# frozen_string_literal: true

require "test_helper"

class KitchenDemoIndexTest < Minitest::Test
  # The 404 without BOTO_DEMO is covered by KitchenDemoAccountsTest: this process boots with BOTO_DEMO=1.
  def test_lists_the_demo_accounts_without_a_session
    response = http(:get, "/demo")

    assert_equal 200, response.status
    assert_equal %w[waiter cook], json(response).map { _1["role"] }
    assert_equal Kitchen::Demo::Accounts::PASSWORD, json(response).first["password"]
  end
end
