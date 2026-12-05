# frozen_string_literal: true

require_relative "renderer_cart"

# Fixture: a parent that renders two badges, and listens to the first one's checked_out.
class RendererPage < Boto::Component
  state :open, Boto::Boolean, default: true
  state :items, [RendererCartItem], default: []
end
