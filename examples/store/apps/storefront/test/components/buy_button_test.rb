# frozen_string_literal: true

require "test_helper"

class Storefront::Components::BuyButtonTest < Minitest::Test
  # Stands for the app's invoker: it answers with the endpoint's return, or raises the error it is given.
  class Invoker
    attr_reader :calls

    def initialize(answer)
      @answer = answer
      @calls = []
    end

    def call(klass, **params)
      @calls << [klass, params]
      raise @answer if @answer.is_a?(Exception)

      @answer
    end
  end

  def test_buy_places_an_order
    invoker = Invoker.new({ id: 7 })
    button = Storefront::Components::BuyButton.build(product_id: 1, invoker:)

    button.buy

    assert_equal "Order 7 placed", button.message
    assert_equal [[Storefront::Orders::Create, { body: { product_id: 1, quantity: 1 } }]], invoker.calls
  end

  def test_buy_a_missing_product_shows_the_failure
    invoker = Invoker.new(Boto::Error::NotFound.new("product 999999 does not exist"))
    button = Storefront::Components::BuyButton.build(product_id: 999_999, invoker:)

    button.buy

    assert_equal "product 999999 does not exist", button.message
  end
end
