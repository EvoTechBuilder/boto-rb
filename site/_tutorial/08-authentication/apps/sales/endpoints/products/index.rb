# frozen_string_literal: true

class Sales::Products::Index < Boto::Endpoint
  get "/products"
  skip :auth
  returns [Sales::ProductSchema]

  def call
    Sales::ProductRepository.all
  end
end
