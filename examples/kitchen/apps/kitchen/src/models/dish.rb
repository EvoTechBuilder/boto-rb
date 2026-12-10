# frozen_string_literal: true

class Kitchen::Dish < Boto::Model
  STATIONS = %w[grill cold drinks].freeze

  field :name, String, max: 120
  field :station, String, max: 16
  field :price, BigDecimal, precision: 8, scale: 2
  field :prep_minutes, Integer
end
