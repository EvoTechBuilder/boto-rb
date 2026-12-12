# frozen_string_literal: true

module Boto
  module Orm
    class Query
      class Expression
        # `column BETWEEN ? AND ?`: both ends inclusive, from a Range such as `1..5`.
        class Between < Expression
          BETWEEN_SQL = " BETWEEN "
          AND_SQL = " AND "

          def initialize(column_name, first, last)
            @column_name = column_name
            @first = first
            @last = last
            freeze
          end

          def write_to(compiler)
            compiler << compiler.quote(@column_name) << BETWEEN_SQL << compiler.bind(@first)
            compiler << AND_SQL << compiler.bind(@last)
          end
        end
      end
    end
  end
end
