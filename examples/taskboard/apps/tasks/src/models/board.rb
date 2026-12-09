# frozen_string_literal: true

class Tasks::Board < Boto::Model
  field :name, String, max: 120
end
