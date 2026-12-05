# frozen_string_literal: true

require "test_helper"

class Backoffice::Views::Products::IndexTest < Minitest::Test
  def test_get_products
    response = Rack::MockRequest.new(APP).get("/products", "HTTP_HOST" => "example.org")

    assert_equal 200, response.status
    assert_includes response.body, "Caneca"
    assert_includes response.body, "Stock: 4"
  end
end
