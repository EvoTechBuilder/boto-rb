# frozen_string_literal: true

module Shop
  module Components
    # The controls of the live orders: each one runs an operation that publishes "orders".
    class OrdersPanel < Boto::Component
      selector "shop-orders-panel"

      action def add_order = Orders::Change.call(:add)

      action def remove_first = Orders::Change.call(:remove_first)

      action def seed = Orders::Change.call(:seed)

      action def reverse_order = Orders::Change.call(:reverse)
    end
  end
end
