# frozen_string_literal: true

# Fixture: a component with its own .css next to it.
class StyledCart < Boto::Component
  selector "styled-cart"
  prop :count, Integer
end
