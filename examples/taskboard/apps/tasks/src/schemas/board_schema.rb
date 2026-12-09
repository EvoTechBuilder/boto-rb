# frozen_string_literal: true

class Tasks::BoardSchema < Boto::Schema
  field :id, Integer
  field :name, String, max: 120
end
