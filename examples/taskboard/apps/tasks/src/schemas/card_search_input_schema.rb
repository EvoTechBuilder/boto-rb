# frozen_string_literal: true

class Tasks::CardSearchInputSchema < Boto::Schema
  field :text, String, min: 1, max: 200
  field :column_id, Integer, required: false
end
