# frozen_string_literal: true

require_relative "../schemas/currency_schema"

module WebAppProject
  # Fixture: the call reads the currency cookie and sets it back; the view mounts the currency it answers.
  class Currency < Boto::Endpoint
    get "/currency"
    returns CurrencySchema
    cookie :currency
    sets_cookie :currency

    def call
      code = get_cookie("currency") || "BRL"
      set_cookie "currency", code
      { code: }
    end
  end
end
