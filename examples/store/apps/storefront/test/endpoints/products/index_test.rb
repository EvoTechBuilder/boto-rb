# frozen_string_literal: true

require "test_helper"

class Storefront::Products::IndexTest < Minitest::Test
  def test_get_products
    Sales::ProductRepository.transaction(rollback: :always) do
      Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      names = Storefront::Products::Index.new.call.map { _1[:name] }

      assert_includes names, "Caneca"
    end
  end
end
