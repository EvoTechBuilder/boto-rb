# frozen_string_literal: true

# Fixture: a child component, with its own selector.
class RendererBadge < Boto::Component
  selector "boto-badge"
  prop :count, Integer

  action def clear; end
end
