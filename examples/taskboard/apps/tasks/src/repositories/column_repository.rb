# frozen_string_literal: true

class Tasks::ColumnRepository < Boto::Repository
  entity Tasks::Column
  table :columns
end
