# frozen_string_literal: true

class Sales::Products::Show < Boto::Endpoint
  get "/products/:id"
  param :id, Integer
  returns Sales::ProductSchema

  def call(id:)
    Sales::ProductRepository.find(id) or not_found
  end
end
