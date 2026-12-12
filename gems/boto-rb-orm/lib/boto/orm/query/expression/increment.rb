# frozen_string_literal: true

module Boto
  module Orm
    class Query
      class Expression
        # `column + n` or `column - n`, the value of an update: the database computes it from the row's current value.
        # It is not a condition, so where refuses it (the Compiler refuses it as a bind too).
        class Increment
          PLUS_SQL = " + "
          MINUS_SQL = " - "

          def initialize(column_name, operator_sql, amount)
            @column_name = column_name
            @operator_sql = operator_sql
            @amount = amount
            freeze
          end

          def write_to(compiler)
            compiler << compiler.quote(@column_name) << @operator_sql
            compiler << compiler.bind(@amount)
          end
        end
      end
    end
  end
end
