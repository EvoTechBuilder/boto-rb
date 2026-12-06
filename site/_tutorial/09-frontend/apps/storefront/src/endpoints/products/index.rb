# frozen_string_literal: true

# The store's product list: the products come from the sales repository, and each row has a buy button.
class Storefront::Products::Index < Boto::PageEndpoint
  get "/products"

  state :products, [Sales::ProductSchema], default: [], readonly: true

  def mount
    self.products = Sales::ProductRepository.all(order: :id).map(&:to_h)
  end
end
