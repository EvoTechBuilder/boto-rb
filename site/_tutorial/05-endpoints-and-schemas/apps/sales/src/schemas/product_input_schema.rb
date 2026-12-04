# frozen_string_literal: true

class Sales::ProductInputSchema < Boto::Schema
  field :name, String
  field :price, BigDecimal
end
