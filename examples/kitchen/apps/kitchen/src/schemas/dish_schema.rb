# frozen_string_literal: true

class Kitchen::DishSchema < Boto::Schema
  field :id, Integer
  field :name, String
  field :station, String
  field :price, BigDecimal, precision: 8, scale: 2
  field :prep_minutes, Integer
end
