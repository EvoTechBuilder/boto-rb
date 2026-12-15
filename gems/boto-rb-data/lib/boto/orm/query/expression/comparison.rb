# frozen_string_literal: true

module Boto
  module Orm
    class Query
      class Expression
        # `column OP ?`, or `column OP other_column` (no bind) when the right side is a Column.
        class Comparison < Expression
          def initialize(column_name, operator_sql, right)
            @column_name = column_name
            @operator_sql = operator_sql
            @right = right
            freeze
          end

          def write_to(compiler)
            compiler << compiler.quote(@column_name) << @operator_sql
            write_right(compiler)
          end

          private

          def write_right(compiler)
            return compiler << compiler.quote(@right.name) if @right.is_a?(Column)

            compiler << compiler.bind(@right)
          end
        end
      end
    end
  end
end
