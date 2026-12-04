# frozen_string_literal: true

class Sales::ProductInputSchema < Boto::Schema
  field :name, String, max: 120
  field :price, BigDecimal, precision: 10, scale: 2
end
