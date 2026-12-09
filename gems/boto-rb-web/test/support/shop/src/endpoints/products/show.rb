# frozen_string_literal: true

module ShopProject
  module Products
    # Fixture: one product; an unknown id fails the endpoint, so the browser gets the error page.
    class Show < Boto::Endpoint
      get "/products/:id"
      param :id, Integer
      returns ProductSchema

      def call(id:) = id == 1 ? { id: 1, name: "Caneca" } : not_found("product #{id} does not exist")
    end
  end
end
