# frozen_string_literal: true

# Fixture: one handler of each kind, and a handler inside each_with_index.
class AnalysisItem < Boto::Schema
  field :id, Integer
  field :name, String
  field :tags, [String]
end

class AnalysisHandlers < Boto::Component
  state :open, Boto::Boolean, default: false
  state :items, [AnalysisItem], default: []
  state :coupon, String, required: false

  action def apply_coupon; end

  arg :index, Integer
  action def remove(index:); end
end
