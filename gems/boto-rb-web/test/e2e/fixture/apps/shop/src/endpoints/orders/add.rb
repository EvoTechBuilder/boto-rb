# frozen_string_literal: true

module Shop
  module Orders
    # Adds an order through its operation, which publishes "orders": the pages that follow it run again.
    class Add < Boto::Endpoint
      post "/orders"
      returns EmptySchema

      def call
        Change.call(:add)
        {}
      end
    end
  end
end
