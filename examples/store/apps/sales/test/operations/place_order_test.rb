# frozen_string_literal: true

require "test_helper"

class Sales::PlaceOrderTest < Minitest::Test
  def test_call
    Sales::ProductRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))
      input = Sales::OrderInputSchema.coerce("product_id" => product.id, "quantity" => 2)

      result = Sales::PlaceOrder.call(input)

      assert result.success?
      assert_equal 2, result.value.quantity
    end
  end

  def test_fails_when_the_product_does_not_exist
    input = Sales::OrderInputSchema.coerce("product_id" => 999_999, "quantity" => 1)

    result = Sales::PlaceOrder.call(input)

    assert result.failure?
    assert_equal :product_not_found, result.failure.code
  end

  def test_fails_when_the_quantity_is_not_positive
    Sales::ProductRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))
      input = Sales::OrderInputSchema.coerce("product_id" => product.id, "quantity" => 0)

      result = Sales::PlaceOrder.call(input)

      assert_equal :invalid_quantity, result.failure.code
    end
  end
end
