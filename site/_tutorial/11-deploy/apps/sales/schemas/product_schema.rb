# frozen_string_literal: true

class Sales::ProductSchema < Boto::Schema
  field :id, Integer
  field :name, String
  field :price, BigDecimal
end
