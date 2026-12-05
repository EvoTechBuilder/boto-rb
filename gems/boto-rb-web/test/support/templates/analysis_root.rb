# frozen_string_literal: true

# Fixture: a server expression at the root; the root is the block.
class AnalysisRoot < Boto::Component
  state :items, [AnalysisItem], default: []
end
