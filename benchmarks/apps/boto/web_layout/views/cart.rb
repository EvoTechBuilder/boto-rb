# frozen_string_literal: true

module BenchWebLayout
  module Views
    # The view of the cart endpoint, as in the web benchmark: the products are a computed, not a state.
    class Cart < Boto::View
      state :count, Integer, default: 0
      computed def products = BenchWebLayout::Cart::PRODUCTS

      arg :by, Integer
      action def add(by:)
        self.count = count + by
      end
    end
  end
end
