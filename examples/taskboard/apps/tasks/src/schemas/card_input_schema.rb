# frozen_string_literal: true

class Tasks::CardInputSchema < Boto::Schema
  field :column_id, Integer
  field :title, String, max: 200
  field :description, String, required: false
end
