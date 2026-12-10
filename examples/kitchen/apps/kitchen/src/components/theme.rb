# frozen_string_literal: true

# The light or dark theme, kept in a cookie: the server reads it on the GET, so the page starts with the right one.
class Kitchen::Components::Theme < Boto::Component
  selector "kitchen-theme"
  state :theme, String, default: "light", store: :cookie

  action def toggle
    self.theme = theme == "dark" ? "light" : "dark"
  end
end
