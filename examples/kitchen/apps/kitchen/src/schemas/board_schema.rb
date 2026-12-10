# frozen_string_literal: true

class Kitchen::BoardSchema < Boto::Schema
  field :orders, [Kitchen::OrderSchema]
  field :stations, [String]
end
