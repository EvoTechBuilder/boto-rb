# frozen_string_literal: true

class Tasks::Column < Boto::Model
  field :name, String, max: 80
  field :position, Integer
  belongs_to :board
end
