# frozen_string_literal: true

require_relative "../../middlewares/deny_unsafe"

module ShopProject
  module Products
    # Fixture: the list the view of the same name renders for a browser, and the JSON of any other client. The
    # middleware refuses the POST of the view's action (see DenyUnsafe).
    class Index < Boto::Endpoint
      get "/products"
      middleware ShopProject::Middlewares::DenyUnsafe
      returns [ProductSchema]

      def call = [{ id: 1, name: "Caneca" }, { id: 2, name: "Camiseta" }]
    end
  end
end
