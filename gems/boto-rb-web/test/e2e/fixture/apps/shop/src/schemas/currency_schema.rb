# frozen_string_literal: true

module Shop
  # Fixture: the currency the shopper chose, read from its cookie by the preferences endpoint.
  class CurrencySchema < Boto::Schema
    field :currency, String
  end
end
