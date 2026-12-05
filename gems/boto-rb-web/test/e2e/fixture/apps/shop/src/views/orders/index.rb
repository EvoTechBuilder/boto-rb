# frozen_string_literal: true

module Shop
  module Views
    module Orders
      # The list follows the "orders" channel: each message makes the page run mount again.
      class Index < Boto::View
        get "/orders"

        state :orders, [Shop::Orders::Order], default: [], readonly: true

        subscribe { "orders" }

        def mount
          self.orders = Shop::Orders::Store.shared.all
        end
      end
    end
  end
end
