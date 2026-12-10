# frozen_string_literal: true

class Tasks::CardSchema < Boto::Schema
  field :id, Integer
  field :column_id, Integer
  field :title, String, max: 200
  field :description, String, required: false
  field :position, Integer
end
