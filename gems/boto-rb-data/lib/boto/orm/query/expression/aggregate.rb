# frozen_string_literal: true

module Boto
  module Orm
    class Query
      class Expression
        # `FUNCTION(column)` of a column (`query[:total].sum`): the left side of a `having` comparison, or what an
        # `order` sorts by. It is not a condition by itself (no `|` or `&`), so a where refuses it.
        class Aggregate
          include Operators

          attr_reader :column_name, :function

          def initialize(column_name:, function:)
            @column_name = column_name
            @function = function
            freeze
          end

          def target = self

          def write_to(compiler)
            compiler << Aggregating::FUNCTION_SQL.fetch(function) << Keywords::CALL_OPEN
            compiler << compiler.column_sql(column_name) << Keywords::CALL_CLOSE
          end
        end
      end
    end
  end
end
