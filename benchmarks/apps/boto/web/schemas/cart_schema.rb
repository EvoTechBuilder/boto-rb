# frozen_string_literal: true

module BenchWeb
  # The return of the cart endpoint: the product names the view mounts.
  class CartSchema < Boto::Schema
    field :products, [String]
  end
end
