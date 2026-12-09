# frozen_string_literal: true

# Mounts the products the endpoint returns. It holds no data source: the list comes from the endpoint.
class Storefront::Views::Products::Index < Boto::View
  state :products, [Sales::ProductSchema], default: [], readonly: true

  def mount(products)
    self.products = products
  end
end
