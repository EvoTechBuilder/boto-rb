# frozen_string_literal: true

class Kitchen::OrderItem < Boto::Model
  belongs_to :order
  belongs_to :dish
  field :quantity, Integer
  field :unit_price, BigDecimal, precision: 8, scale: 2
end
