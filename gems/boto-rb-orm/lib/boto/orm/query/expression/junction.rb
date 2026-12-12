# frozen_string_literal: true

module Boto
  module Orm
    class Query
      class Expression
        # `(left AND right)` or `(left OR right)`; the parentheses keep the precedence of the builder.
        class Junction < Expression
          AND_SQL = " AND "
          OR_SQL = " OR "

          def initialize(operator_sql, left, right)
            @operator_sql = operator_sql
            @left = left
            @right = right
            freeze
          end

          def write_to(compiler)
            compiler << OPEN_PAREN
            @left.write_to(compiler)
            compiler << @operator_sql
            @right.write_to(compiler)
            compiler << CLOSE_PAREN
          end
        end
      end
    end
  end
end
