# frozen_string_literal: true

class Kitchen::OrderInputSchema < Boto::Schema
  field :table_number, Integer, min: 1
  field :items, [Kitchen::OrderLineInputSchema]
end
