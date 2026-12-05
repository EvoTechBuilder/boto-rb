# frozen_string_literal: true

require_relative "renderer_price"

# Fixture: a parent whose decimal state feeds a child's input.
class RendererTotal < Boto::Component
  state :total, BigDecimal, default: BigDecimal("0")
end
