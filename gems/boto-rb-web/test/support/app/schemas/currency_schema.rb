# frozen_string_literal: true

module WebAppProject
  # Fixture: the currency the endpoint answers, which its view mounts.
  class CurrencySchema < Boto::Schema
    field :code, String
  end
end
