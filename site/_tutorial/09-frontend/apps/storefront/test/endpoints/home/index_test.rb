# frozen_string_literal: true

require "test_helper"

class StorefrontHomeTest < Minitest::Test
  def test_home_renders_the_counter_at_zero
    response = Rack::MockRequest.new(APP).get("/", "HTTP_HOST" => "example.org")

    assert_equal 200, response.status
    assert_includes response.body, "Count: 0"
    assert_includes response.body, "<!DOCTYPE html>"
  end
end
