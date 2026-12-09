# frozen_string_literal: true

require "test_helper"

class Tasks::Demo::IndexTest < Minitest::Test
  # The 404 without BOTO_DEMO is covered by Tasks::Demo::AccountsTest: this process boots with BOTO_DEMO=1.
  def test_lists_the_demo_access_without_a_token
    response = http(:get, "/demo")

    assert_equal 200, response.status
    access = json(response).first
    assert_equal %w[login password role where], access.keys.sort
    assert_equal "demo@taskboard.example", access["login"]
  end
end
