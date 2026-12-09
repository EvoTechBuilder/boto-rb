# frozen_string_literal: true

module Shop
  module Views
    module Preferences
      # The currency comes from the endpoint's cookie; choosing one writes the cookie from the view's action.
      class Show < Boto::View
        state :currency, String

        def mount(preferences)
          self.currency = preferences[:currency]
        end

        arg :code, String
        action def choose(code:)
          set_cookie "currency", code
          self.currency = code
        end
      end
    end
  end
end
