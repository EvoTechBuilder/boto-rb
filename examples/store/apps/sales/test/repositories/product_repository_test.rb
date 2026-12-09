# frozen_string_literal: true

require "test_helper"

class Sales::ProductRepositoryTest < Minitest::Test
  def test_create_and_find
    Sales::ProductRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      assert_equal "Caneca", Sales::ProductRepository.find!(product.id).name
    end
  end
end
