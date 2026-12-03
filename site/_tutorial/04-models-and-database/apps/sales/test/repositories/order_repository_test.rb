# frozen_string_literal: true

require "test_helper"

class Sales::OrderRepositoryTest < Minitest::Test
  def test_create_and_find
    Sales::OrderRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))
      order = Sales::OrderRepository.create(product_id: product.id, quantity: 2)

      assert_equal 2, Sales::OrderRepository.find!(order.id).quantity
    end
  end
end
