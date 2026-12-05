# frozen_string_literal: true

# Fixture: a child with a decimal input, to check how the parent writes it in data-inputs.
class RendererPrice < Boto::Component
  selector "boto-price"
  input :amount, BigDecimal
end
