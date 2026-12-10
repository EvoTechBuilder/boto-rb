# frozen_string_literal: true

module BenchWebLayout
  # The cart of the layout benchmark: the same 50 products as the web benchmark's cart endpoint.
  class Cart < Boto::Endpoint
    get "/cart"
    returns CartSchema

    def call = { products: PRODUCTS }

    PRODUCTS = Array.new(50) { |index| "Produto #{index + 1}" }.freeze
  end
end
