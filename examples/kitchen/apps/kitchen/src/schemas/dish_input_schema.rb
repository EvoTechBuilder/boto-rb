# frozen_string_literal: true

# A new dish, as the cook fills it in. The limits are the table's and the stations the board filters by, so a value
# the database or the board would not take is a 422 here, on its field.
class Kitchen::DishInputSchema < Boto::Schema
  field :name, String, min: 1, max: 120
  field :station, String, enum: Kitchen::Dish::STATIONS
  field :price, BigDecimal, precision: 8, scale: 2
  field :prep_minutes, Integer, min: 1, max: 240
end
