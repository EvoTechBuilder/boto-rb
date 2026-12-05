# frozen_string_literal: true

# Fixture: a server block (Time is a constant, so the if stays on the server).
class RendererNote < Boto::Component
  state :items, [RendererCartItem], default: []
end
