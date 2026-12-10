# frozen_string_literal: true

# The whole board as the stream sends it first, and as GET /boards/:id/columns returns it.
class Tasks::BoardStateSchema < Boto::Schema
  field :columns, [Tasks::BoardColumnSchema]
end
