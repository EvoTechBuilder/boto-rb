# frozen_string_literal: true

module BenchWeb
  module Views
    # The view of the cart endpoint. The products are the endpoint's constant, read as a computed (not a state), so the
    # snapshot does not carry them: the same case the web_page baseline measured. shortcut: a view with the endpoint's
    # data in its states carries it in the snapshot (about +23 allocations per action), upgrade if the data is served
    # from the endpoint's return instead.
    class Cart < Boto::View
      state :count, Integer, default: 0
      computed def products = BenchWeb::Cart::PRODUCTS

      arg :by, Integer
      action def add(by:)
        self.count = count + by
      end
    end
  end
end
