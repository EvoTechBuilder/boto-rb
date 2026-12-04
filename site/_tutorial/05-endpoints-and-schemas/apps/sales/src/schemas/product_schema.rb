# frozen_string_literal: true

class Sales::ProductSchema < Boto::Schema
  field :id, Integer
  field :name, String, max: 120
  field :price, BigDecimal, precision: 10, scale: 2
end
