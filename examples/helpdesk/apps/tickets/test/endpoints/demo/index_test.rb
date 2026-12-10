# frozen_string_literal: true

require "test_helper"

class Tickets::Demo::IndexTest < Minitest::Test
  def test_lists_the_demo_accounts_without_a_token
    response = http(:get, "/demo")

    assert_equal 200, response.status
    assert_equal %w[agent customer], json(response).map { _1["role"] }.sort
  end

  def test_the_listed_password_signs_in
    Tickets::Demo::Seed.call(env: TEST_ENV)
    account = json(http(:get, "/demo")).find { _1["role"] == "customer" }

    response = http(:post, "/auth/login", body: { email: account["login"], password: account["password"] })

    assert_equal 200, response.status
  end
end
