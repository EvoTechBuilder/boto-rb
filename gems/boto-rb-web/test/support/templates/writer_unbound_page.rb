# frozen_string_literal: true

# Fixture: a parent whose child gets no input, so the child's input is null in the browser too.
class WriterUnboundPage < Boto::Component
  state :label, String, required: false
end
