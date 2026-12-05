# frozen_string_literal: true

# Fixture: a server expression inside an if; the block's deps are the cond's and the expression's.
class AnalysisConstant < Boto::Component
  state :open, Boto::Boolean, default: false
  state :items, [AnalysisItem], default: []
  state :coupon, String, required: false
end
