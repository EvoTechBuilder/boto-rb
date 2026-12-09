# frozen_string_literal: true

module ShopProject
  module Views
    module Products
      # Fixture: mounts one product, rendered by show.html.erb.
      class Show < Boto::View
        state :product, ProductSchema, required: false

        def mount(product)
          self.product = product
        end
      end
    end
  end
end
