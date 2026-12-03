# frozen_string_literal: true

class Sales::OrderInputSchema < Boto::Schema
  field :product_id, Integer
  field :quantity, Integer
end
