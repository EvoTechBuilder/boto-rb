# frozen_string_literal: true

module Shop
  module Cart
    # The page only holds the cart component.
    class Index < Boto::Endpoint
      get "/cart"
      returns EmptySchema

      def call = {}
    end
  end
end
