# frozen_string_literal: true

require "test_helper"

class Sales::Products::ShowTest < Minitest::Test
  def test_get_products_id
    Sales::ProductRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      response = Rack::MockRequest.new(APP).get("/products/#{product.id}", "HTTP_AUTHORIZATION" => "Bearer test-token")

      assert_equal 200, response.status
      assert_equal "Caneca", JSON.parse(response.body)["name"]
    end
  end

  def test_get_missing_product_is_404
    response = Rack::MockRequest.new(APP).get("/products/999999", "HTTP_AUTHORIZATION" => "Bearer test-token")

    assert_equal 404, response.status
  end
end
