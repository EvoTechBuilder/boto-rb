# frozen_string_literal: true

module Shop
  module Components
    # The theme of the layout: the cookie keeps the choice, and the layout reads it into <html> before any JavaScript.
    class Theme < Boto::Component
      selector "shop-theme"
      state :mode, String, default: "light", store: :cookie, cookie: :fixture_theme

      action def toggle
        self.mode = mode == "light" ? "dark" : "light"
      end
    end
  end
end
