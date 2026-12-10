# frozen_string_literal: true

# A line of the waiter's draft: what the page shows (name and price come from the menu when the line is added).
class Kitchen::DraftLineSchema < Boto::Schema
  field :dish_id, Integer
  field :name, String
  field :price, BigDecimal, precision: 8, scale: 2
  field :quantity, Integer, min: 1
end
