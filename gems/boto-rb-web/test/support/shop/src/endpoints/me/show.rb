# frozen_string_literal: true

module ShopProject
  module Me
    # Fixture: the shopper of the request, read by the current-user component through its source.
    class Show < Boto::Endpoint
      get "/me"
      returns MeSchema

      def call = { name: "Ana" }
    end
  end
end
