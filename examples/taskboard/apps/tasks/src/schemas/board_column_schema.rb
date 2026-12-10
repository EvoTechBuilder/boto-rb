# frozen_string_literal: true

class Tasks::BoardColumnSchema < Boto::Schema
  field :id, Integer
  field :name, String, max: 80
  field :position, Integer
  field :cards, [Tasks::CardSchema]
end
