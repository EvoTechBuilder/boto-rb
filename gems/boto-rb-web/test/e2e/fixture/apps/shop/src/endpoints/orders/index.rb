# frozen_string_literal: true

module Shop
  module Orders
    # The list the view mounts; the view's "orders" subscription runs this endpoint again on each message.
    class Index < Boto::Endpoint
      get "/orders"
      returns [Shop::Orders::Order]

      def call = Shop::Orders::Store.shared.all
    end
  end
end
