# frozen_string_literal: true

module ShopProject
  module Products
    # Fixture: the list the view of the same name renders for a browser, and the JSON of any other client.
    class Index < Boto::Endpoint
      get "/products"
      returns [ProductSchema]

      def call = [{ id: 1, name: "Caneca" }, { id: 2, name: "Camiseta" }]
    end
  end
end
