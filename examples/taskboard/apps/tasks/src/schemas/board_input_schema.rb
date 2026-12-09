# frozen_string_literal: true

class Tasks::BoardInputSchema < Boto::Schema
  field :name, String, max: 120
end
