# frozen_string_literal: true

# Fixture: a handler that is neither an action nor an assignment.
class AnalysisInvalid < Boto::Component
  state :open, Boto::Boolean, default: false
end
