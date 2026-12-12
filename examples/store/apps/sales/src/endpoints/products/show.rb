# frozen_string_literal: true

class Sales::Products::Show < Boto::Endpoint
  repository :product_repository
  get "/products/:id"
  param :id, Integer
  returns Sales::ProductSchema

  def call(id:)
    product_repository.find(id) or not_found
  end
end
