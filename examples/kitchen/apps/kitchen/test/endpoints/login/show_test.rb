# frozen_string_literal: true

require "test_helper"

class KitchenLoginShowTest < Minitest::Test
  def test_the_page_return_has_the_demo_accounts_and_no_token
    body = json(http(:get, "/login"))

    assert_equal %w[waiter cook], body["demo"].map { _1["role"] }
    refute body.key?("csrf_token")
  end

  def test_the_page_head_has_the_csrf_token_of_the_session
    token = csrf_of(http(:get, "/login", accept: "text/html"))

    refute_empty token
  end

  def test_the_page_renders_the_login_form_with_the_logo
    response = http(:get, "/login", accept: "text/html")

    assert_equal 200, response.status
    assert_includes response.body, 'action="/login"'
    assert_includes response.body, "Acesso de demonstração"
    assert_includes response.body, "boto-logo.svg"
  end
end
