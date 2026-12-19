# frozen_string_literal: true

class Sales::Products::Create < Boto::Endpoint
  repository :product_repository
  post "/products"
  body Sales::ProductInputSchema
  returns Sales::ProductSchema

  def call(body:)
    product_repository.create(**body.to_h)
  end
end
