# frozen_string_literal: true

require "test_helper"

class Storefront::Products::IndexTest < Minitest::Test
  def test_get_products
    Sales::ProductRepository.test_transaction do
      Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      names = Storefront::Products::Index.new.call.map { it[:name] }

      assert_includes names, "Caneca"
    end
  end
end
