# frozen_string_literal: true

module Shop
  # Fixture: an option of the long list of the /ui page.
  class TableSchema < Boto::Schema
    field :id, String
    field :name, String
  end
end
