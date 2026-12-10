# frozen_string_literal: true

require "test_helper"

class Scheduling::Demo::IndexTest < Minitest::Test
  # The 404 without BOTO_DEMO is covered by Scheduling::Demo::AccountsTest: this process boots with BOTO_DEMO=1.
  def test_lists_the_demo_access_without_a_key_or_token
    response = http(:get, "/demo", key: nil)

    assert_equal 200, response.status
    assert_equal %w[partner administrator], json(response).map { _1["role"] }
    partner = json(response).first
    assert_equal Scheduling::Demo::Accounts::PARTNER_KEY, partner["key"]
  end

  def test_the_demo_key_opens_the_partner_routes_once_seeded
    Scheduling::Demo::Seed.call(env: TEST_ENV)

    response = http(:get, "/v2/doctors", key: Scheduling::Demo::Accounts::PARTNER_KEY)

    assert_equal 200, response.status
  end
end
