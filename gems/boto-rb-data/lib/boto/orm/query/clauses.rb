# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # What a builder step changes: a step builds a new Query with a new Clauses, the old one stays as it was.
      Clauses = Data.define(:wheres, :orders, :columns, :limit_value, :offset_value)
      Clauses::EMPTY = Clauses.new(wheres: [].freeze, orders: [].freeze, columns: nil, limit_value: nil,
                                   offset_value: nil).freeze
    end
  end
end
