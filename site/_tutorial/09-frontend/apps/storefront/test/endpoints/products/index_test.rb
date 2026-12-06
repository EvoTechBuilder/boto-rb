# frozen_string_literal: true

require "test_helper"

class Storefront::Products::IndexTest < Minitest::Test
  def test_get_products
    Sales::ProductRepository.transaction(rollback: :always) do
      Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      response = Rack::MockRequest.new(APP).get("/products", "HTTP_HOST" => "example.org")

      assert_equal 200, response.status
      assert_includes response.body, "Caneca - 19.9"
    end
  end
end
