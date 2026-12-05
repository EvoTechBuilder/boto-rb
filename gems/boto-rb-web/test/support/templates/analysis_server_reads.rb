# frozen_string_literal: true

require_relative "analysis_handlers"

# Fixture: the reads the browser cannot run are listed with their line (an if condition, an output and an each body).
class AnalysisServerReads < Boto::Component
  state :items, [AnalysisItem], default: []
end
