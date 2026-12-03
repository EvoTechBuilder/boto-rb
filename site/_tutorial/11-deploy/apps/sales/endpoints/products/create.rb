# frozen_string_literal: true

class Sales::Products::Create < Boto::Endpoint
  post "/products"
  body Sales::ProductInputSchema
  returns Sales::ProductSchema

  def call(body:)
    Sales::ProductRepository.create(**body.to_h)
  end
end
