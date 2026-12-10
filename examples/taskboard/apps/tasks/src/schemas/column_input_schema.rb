# frozen_string_literal: true

class Tasks::ColumnInputSchema < Boto::Schema
  field :name, String, max: 80
end
