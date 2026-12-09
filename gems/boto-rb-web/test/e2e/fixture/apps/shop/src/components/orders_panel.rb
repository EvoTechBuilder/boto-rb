# frozen_string_literal: true

module Shop
  module Components
    # The controls of the live orders: each one runs an endpoint of the orders, which runs its operation (the one that
    # publishes "orders"). A component runs endpoints through the request's invoker, never an operation itself.
    class OrdersPanel < Boto::Component
      selector "shop-orders-panel"

      action def add_order = call_endpoint(Shop::Orders::Add)

      action def remove_first = call_endpoint(Shop::Orders::RemoveFirst)

      action def seed = call_endpoint(Shop::Orders::Seed)

      action def reverse_order = call_endpoint(Shop::Orders::Reverse)
    end
  end
end
