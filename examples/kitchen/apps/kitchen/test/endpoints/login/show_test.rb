# frozen_string_literal: true

require "test_helper"

class KitchenLoginShowTest < Minitest::Test
  def test_the_page_return_has_a_csrf_token_and_the_demo_accounts
    body = json(http(:get, "/login"))

    refute_empty body["csrf_token"]
    assert_equal %w[waiter cook], body["demo"].map { _1["role"] }
  end

  def test_the_page_renders_the_login_form_with_the_logo
    response = http(:get, "/login", accept: "text/html")

    assert_equal 200, response.status
    assert_includes response.body, 'action="/login"'
    assert_includes response.body, "Acesso de demonstração"
    assert_includes response.body, "boto-logo.svg"
  end
end
