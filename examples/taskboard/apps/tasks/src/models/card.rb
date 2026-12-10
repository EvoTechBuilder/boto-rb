# frozen_string_literal: true

class Tasks::Card < Boto::Model
  belongs_to :board
  belongs_to :column
  field :title, String, max: 200
  field :description, String, required: false, text: true
  field :position, Integer
end
