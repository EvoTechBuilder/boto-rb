# frozen_string_literal: true

module Shop
  module Views
    module Orders
      # The list follows the "orders" channel: each message runs the endpoint again and mounts its new return.
      class Index < Boto::View
        state :orders, [Shop::Orders::Order], default: [], readonly: true

        subscribe { "orders" }

        def mount(orders)
          self.orders = orders
        end
      end
    end
  end
end
