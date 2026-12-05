# frozen_string_literal: true

module BenchWeb
  module Views
    # The cart of the web benchmarks: a page with 50 products and one action that adds to the count.
    class Cart < Boto::View
      get "/cart"

      state :count, Integer, default: 0

      arg :by, Integer
      action def add(by:)
        self.count = count + by
      end

      computed def products = PRODUCTS

      PRODUCTS = Array.new(50) { |index| "Produto #{index + 1}" }.freeze
    end
  end
end
