# frozen_string_literal: true

class Kitchen::OrderLineInputSchema < Boto::Schema
  field :dish_id, Integer
  field :quantity, Integer, min: 1
end
