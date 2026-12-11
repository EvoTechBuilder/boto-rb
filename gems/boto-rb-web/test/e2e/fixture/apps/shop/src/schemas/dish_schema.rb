# frozen_string_literal: true

module Shop
  # Fixture: the body of a dish, sent by the form of dishes/new (its fields are the form's states).
  class DishSchema < Boto::Schema
    field :name, String, max: 40
    field :quantity, Integer, min: 1
    field :price, BigDecimal, precision: 6, scale: 2, required: false
    field :notes, String, max: 200, required: false
    field :vegan, Boto::Boolean, required: false
    field :category, String
  end
end
