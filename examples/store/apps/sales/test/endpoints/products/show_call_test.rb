# frozen_string_literal: true

require "test_helper"

class Sales::Products::ShowCallTest < Minitest::Test
  def test_call_returns_the_product
    Sales::ProductRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      assert_equal "Caneca", Sales::Products::Show.new.call(id: product.id).name
    end
  end

  def test_call_raises_not_found_for_a_missing_product
    assert_raises(Boto::Error::NotFound) { Sales::Products::Show.new.call(id: 999_999) }
  end
end
