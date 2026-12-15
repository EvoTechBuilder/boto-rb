# frozen_string_literal: true

module Boto
  module Orm
    class Query
      class Expression
        # `NOT (condition)`, from `!condition`.
        class Negation < Expression
          NOT_OPEN_SQL = "NOT ("

          def initialize(expression)
            @expression = expression
            freeze
          end

          def write_to(compiler)
            compiler << NOT_OPEN_SQL
            @expression.write_to(compiler)
            compiler << CLOSE_PAREN
          end
        end
      end
    end
  end
end
