# frozen_string_literal: true

module ShopProject
  module Views
    module Products
      # Fixture: mounts the endpoint's list, rendered by index.html.erb.
      class Index < Boto::View
        state :products, [ProductSchema], default: []

        def mount(products)
          self.products = products
        end
      end
    end
  end
end
