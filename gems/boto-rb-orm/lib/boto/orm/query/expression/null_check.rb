# frozen_string_literal: true

module Boto
  module Orm
    class Query
      class Expression
        # `column IS NULL` or `column IS NOT NULL`.
        class NullCheck < Expression
          IS_NULL_SQL = " IS NULL"
          IS_NOT_NULL_SQL = " IS NOT NULL"

          def initialize(column_name, negated:)
            @column_name = column_name
            @suffix_sql = negated ? IS_NOT_NULL_SQL : IS_NULL_SQL
            freeze
          end

          def write_to(compiler)
            compiler << compiler.quote(@column_name) << @suffix_sql
          end
        end
      end
    end
  end
end
