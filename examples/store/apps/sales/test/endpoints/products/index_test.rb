# frozen_string_literal: true

require "test_helper"

class Sales::Products::IndexTest < Minitest::Test
  def test_get_products
    Sales::ProductRepository.test_transaction do
      Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      response = Rack::MockRequest.new(APP).get("/products", "HTTP_AUTHORIZATION" => "Bearer test-token")

      assert_equal 200, response.status
      assert_includes JSON.parse(response.body).map { it["name"] }, "Caneca"
    end
  end
end
