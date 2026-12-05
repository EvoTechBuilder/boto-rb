# frozen_string_literal: true

# Fixture: a component with its own .css next to it, so its rules are scoped to it.
class ScopedBadge < Boto::Component
  selector "scoped-badge"
  input :label, String
end
