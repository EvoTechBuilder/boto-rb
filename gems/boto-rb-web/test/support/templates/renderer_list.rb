# frozen_string_literal: true

require_relative "renderer_cart"

# Fixture: a child inside an each, and a server output that makes the each a block.
class RendererList < Boto::Component
  state :items, [RendererCartItem], default: []
end
