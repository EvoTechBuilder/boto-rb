# frozen_string_literal: true

module Shop
  module Orders
    # Seeds the orders through their operation, which publishes "orders".
    class Seed < Boto::Endpoint
      post "/orders/seed"
      returns EmptySchema

      def call
        Change.call(:seed)
        {}
      end
    end
  end
end
