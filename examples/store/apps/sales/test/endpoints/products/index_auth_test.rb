# frozen_string_literal: true

require "test_helper"

class Sales::Products::IndexAuthTest < Minitest::Test
  def test_get_products_without_token_is_public
    response = Rack::MockRequest.new(APP).get("/products")

    assert_equal 200, response.status
  end
end
