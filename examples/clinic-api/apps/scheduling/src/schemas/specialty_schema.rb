# frozen_string_literal: true

class Scheduling::SpecialtySchema < Boto::Schema
  field :id, Integer
  field :name, String, max: 120
end
