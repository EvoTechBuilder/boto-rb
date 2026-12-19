# frozen_string_literal: true

class Sales::Products::Index < Boto::Endpoint
  repository :product_repository
  get "/products"
  returns [Sales::ProductSchema]

  def call
    product_repository.all
  end
end
