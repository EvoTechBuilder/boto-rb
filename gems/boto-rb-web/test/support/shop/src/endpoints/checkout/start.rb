# frozen_string_literal: true

module ShopProject
  module Checkout
    # Fixture: pays the cart and redirects to its receipt. A view's action follows the Location through the browser.
    class Start < Boto::Endpoint
      post "/checkout"
      redirects

      def call = redirect_to("/receipts/1")
    end
  end
end
