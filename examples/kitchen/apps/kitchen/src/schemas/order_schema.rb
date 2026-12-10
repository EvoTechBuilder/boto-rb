# frozen_string_literal: true

class Kitchen::OrderSchema < Boto::Schema
  field :id, Integer
  field :code, String
  field :table_number, Integer
  field :status, String
  field :total, BigDecimal, precision: 8, scale: 2
  field :placed_at, Time
  field :items, [Kitchen::OrderLineSchema]
end
