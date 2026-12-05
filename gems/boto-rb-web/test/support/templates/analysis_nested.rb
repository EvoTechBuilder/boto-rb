# frozen_string_literal: true

# Fixture: a server expression in an inner each marks the outer each.
class AnalysisNested < Boto::Component
  state :items, [AnalysisItem], default: []
end
