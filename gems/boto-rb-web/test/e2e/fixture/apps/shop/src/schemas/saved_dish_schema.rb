# frozen_string_literal: true

module Shop
  # Fixture: what the dish endpoint answers once the dish is saved.
  class SavedDishSchema < Boto::Schema
    field :name, String
  end
end
