# frozen_string_literal: true

class Tasks::CardMoveInputSchema < Boto::Schema
  field :column_id, Integer
  field :position, Integer, min: 0
end
