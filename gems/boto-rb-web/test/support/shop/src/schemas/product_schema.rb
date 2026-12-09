# frozen_string_literal: true

module ShopProject
  # Fixture: a product as its endpoints return it and as its views state it.
  class ProductSchema < Boto::Schema
    field :id, Integer
    field :name, String
  end
end
