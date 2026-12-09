# frozen_string_literal: true

module Shop
  module Orders
    # Removes the first order through its operation, which publishes "orders".
    class RemoveFirst < Boto::Endpoint
      post "/orders/remove-first"
      returns EmptySchema

      def call
        Change.call(:remove_first)
        {}
      end
    end
  end
end
