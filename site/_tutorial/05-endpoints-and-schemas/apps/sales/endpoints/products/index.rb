# frozen_string_literal: true

class Sales::Products::Index < Boto::Endpoint
  get "/products"
  returns [Sales::ProductSchema]

  def call
    Sales::ProductRepository.all
  end
end
