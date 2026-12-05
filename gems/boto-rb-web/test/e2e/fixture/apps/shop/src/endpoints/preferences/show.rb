# frozen_string_literal: true

module Shop
  module Preferences
    # The currency is a cookie the page writes: the choice comes back on the next visit.
    class Show < Boto::PageEndpoint
      get "/preferences"

      state :currency, String

      def mount
        self.currency = request.cookies.fetch("currency", "BRL")
      end

      arg :code, String
      action def choose(code:)
        set_cookie "currency", code
        self.currency = code
      end
    end
  end
end
