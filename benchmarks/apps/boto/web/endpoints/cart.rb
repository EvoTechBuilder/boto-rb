# frozen_string_literal: true

module BenchWeb
  # The cart of the web benchmarks: the endpoint of the cart page, with 50 products.
  class Cart < Boto::Endpoint
    get "/cart"
    returns CartSchema

    def call = { products: PRODUCTS }

    PRODUCTS = Array.new(50) { |index| "Produto #{index + 1}" }.freeze
  end
end
