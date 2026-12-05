# frozen_string_literal: true

module Shop
  module Orders
    # Changes the orders, then publishes on "orders": the pages that follow it refresh, the message is only a signal.
    class Change < Boto::Operation
      SEED_COUNT = 200

      def call
        apply(Store.shared, input)
        publish("orders", :changed, nil)
      end

      private

      def apply(store, action)
        case action
        when :add then store.add
        when :remove_first then store.remove_first
        when :reverse then store.reverse!
        when :seed then store.seed(SEED_COUNT)
        end
      end
    end
  end
end
