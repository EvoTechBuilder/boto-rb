# frozen_string_literal: true

module ShopProject
  module Views
    # Fixture: the view of ShopProject::Vault. Its stock badge reads product 9, which the endpoint denies.
    class Vault < Boto::View
      state :product, ProductSchema, required: false

      def mount(product)
        self.product = product
      end
    end
  end
end
