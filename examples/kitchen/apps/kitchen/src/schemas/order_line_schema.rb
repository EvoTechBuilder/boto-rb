# frozen_string_literal: true

class Kitchen::OrderLineSchema < Boto::Schema
  field :dish_id, Integer
  field :name, String
  field :station, String
  field :quantity, Integer
  field :unit_price, BigDecimal, precision: 8, scale: 2
end
