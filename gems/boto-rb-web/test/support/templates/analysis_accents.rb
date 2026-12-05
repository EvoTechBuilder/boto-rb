# frozen_string_literal: true

# Fixture: accented text in the template, and one handler to show the rest of it parsed.
class AnalysisAccents < Boto::Component
  state :open, Boto::Boolean, default: false
end
