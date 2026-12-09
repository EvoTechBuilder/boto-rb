# frozen_string_literal: true

require "test_helper"

class Storefront::Orders::CreateTest < Minitest::Test
  def test_create_places_an_order
    Sales::ProductRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))
      body = Sales::OrderInputSchema.coerce("product_id" => product.id, "quantity" => 1)

      order = Storefront::Orders::Create.new.call(body:)

      refute_nil order.id
    end
  end

  def test_create_a_missing_product_is_not_found
    body = Sales::OrderInputSchema.coerce("product_id" => 999_999, "quantity" => 1)

    error = assert_raises(Boto::Error::NotFound) { Storefront::Orders::Create.new.call(body:) }

    assert_equal "product 999999 does not exist", error.message
  end
end
