# frozen_string_literal: true

module Boto
  module Orm
    class Query
      class Expression
        # LIKE or ILIKE with the pattern bound; the dialect decides the keyword and the ESCAPE clause.
        class Pattern < Expression
          def initialize(column_name, pattern, case_insensitive:)
            @column_name = column_name
            @pattern = pattern
            @case_insensitive = case_insensitive
            freeze
          end

          def write_to(compiler)
            dialect = compiler.dialect
            column_sql = compiler.column_sql(@column_name)
            placeholder_sql = compiler.bind(@pattern)
            compiler << (if @case_insensitive
                           dialect.ilike(column_sql,
                                         placeholder_sql)
                         else
                           dialect.like(column_sql, placeholder_sql)
                         end)
          end
        end
      end
    end
  end
end
