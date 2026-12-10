# frozen_string_literal: true

class Tasks::ColumnSchema < Boto::Schema
  field :id, Integer
  field :name, String, max: 80
  field :position, Integer
end
