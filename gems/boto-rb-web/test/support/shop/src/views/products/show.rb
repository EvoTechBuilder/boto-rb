# frozen_string_literal: true

module ShopProject
  module Views
    module Products
      # Fixture: mounts one product, rendered by show.html.erb. It subscribes to the product's channel.
      class Show < Boto::View
        state :product, ProductSchema, required: false

        subscribe { "product:#{id}" }

        def mount(product)
          self.product = product
        end
      end
    end
  end
end
