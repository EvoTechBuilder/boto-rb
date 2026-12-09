# frozen_string_literal: true

module Shop
  module Orders
    # Reverses the orders through their operation, which publishes "orders".
    class Reverse < Boto::Endpoint
      patch "/orders/reverse"
      returns EmptySchema

      def call
        Change.call(:reverse)
        {}
      end
    end
  end
end
