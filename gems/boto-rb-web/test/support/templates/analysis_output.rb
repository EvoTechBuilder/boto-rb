# frozen_string_literal: true

require_relative "analysis_handlers"

# Fixture: a server output at the root is a block of its own, not the root.
class AnalysisOutput < Boto::Component
  state :items, [AnalysisItem], default: []
end
