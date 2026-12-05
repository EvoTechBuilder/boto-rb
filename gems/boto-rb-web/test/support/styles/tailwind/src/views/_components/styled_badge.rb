# frozen_string_literal: true

# Fixture: a component whose .css uses @apply, so it needs Tailwind.
class StyledBadge < Boto::Component
  selector "styled-badge"
  input :label, String
end
