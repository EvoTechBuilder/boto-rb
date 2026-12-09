# frozen_string_literal: true

module Shop
  module Preferences
    # The currency is a cookie the page writes from its view: the choice comes back on the next visit.
    class Show < Boto::Endpoint
      get "/preferences"
      cookie :currency
      returns CurrencySchema

      def call = { currency: get_cookie(:currency) || "BRL" }
    end
  end
end
