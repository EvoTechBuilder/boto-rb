# frozen_string_literal: true

module ShopProject
  module Cart
    # Fixture: adds a product to the cart. Product 2 is out of stock, so it fails with the 422 of a view's call.
    class Add < Boto::Endpoint
      post "/cart"
      param :product_id, Integer
      returns ProductSchema

      def call(product_id:)
        return { id: 1, name: "Caneca" } if product_id == 1

        raise Boto::Error::Unprocessable.new([{ param: "product_id", message: "is out of stock" }])
      end
    end
  end
end
