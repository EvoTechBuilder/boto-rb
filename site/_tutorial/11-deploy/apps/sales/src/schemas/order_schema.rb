# frozen_string_literal: true

class Sales::OrderSchema < Boto::Schema
  field :id, Integer
  field :product_id, Integer
  field :quantity, Integer
end
