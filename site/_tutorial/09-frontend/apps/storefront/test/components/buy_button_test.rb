# frozen_string_literal: true

require "test_helper"

class Storefront::Components::BuyButtonTest < Minitest::Test
  def test_buy_places_an_order
    Sales::ProductRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))
      button = Storefront::Components::BuyButton.build(product_id: product.id)

      button.buy

      assert_match(/\AOrder \d+ placed\z/, button.message)
    end
  end

  def test_buy_a_missing_product_shows_the_failure
    button = Storefront::Components::BuyButton.build(product_id: 999_999)

    button.buy

    assert_equal "product 999999 does not exist", button.message
  end
end
