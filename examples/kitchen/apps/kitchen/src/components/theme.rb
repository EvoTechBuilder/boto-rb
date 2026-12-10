# frozen_string_literal: true

# The light or dark theme, kept in the kitchen_theme cookie: the server reads it on the GET, so the page starts with the
# right one, and the layout sets it on <html> for the dark variant of the CSS.
class Kitchen::Components::Theme < Boto::Component
  selector "kitchen-theme"
  state :theme, String, default: "light", store: :cookie, cookie: :kitchen_theme

  action def toggle
    self.theme = theme == "dark" ? "light" : "dark"
  end
end
