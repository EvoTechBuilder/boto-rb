# frozen_string_literal: true

# The store's product list: the products come from the sales repository, and the view mounts them.
class Storefront::Products::Index < Boto::Endpoint
  get "/products"
  returns [Sales::ProductSchema]

  def call = Sales::ProductRepository.all(order: :id).map(&:to_h)
end
