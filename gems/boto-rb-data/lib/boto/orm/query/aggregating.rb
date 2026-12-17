# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # The aggregate finals: each one is a single SELECT FUNCTION(column) over the where and distinct of the query.
      # order, limit and offset never reach that SQL, so they do not change the result. With a group, the query gives
      # one value per group instead (see Compiler#compile_grouped_aggregate).
      module Aggregating
        FUNCTION_SQL = { count: "COUNT", sum: "SUM", average: "AVG", minimum: "MIN", maximum: "MAX" }.freeze

        # Without a name it is the row count of the query; with one, COUNT(column) skips the NULLs.
        def count(name = nil)
          return executor!.count(self) if name.nil? && !grouped?

          run_aggregate(:count, name.nil? ? nil : resolve(name))
        end

        def sum(name) = run_aggregate(:sum, resolve(name))
        def average(name) = run_aggregate(:average, resolve(name))
        def minimum(name) = run_aggregate(:minimum, resolve(name))
        def maximum(name) = run_aggregate(:maximum, resolve(name))

        def aggregate_sql(function, column) = Compiler.new(self).compile_aggregate(FUNCTION_SQL.fetch(function), column)

        private

        # A nil column is COUNT(*), which only a grouped count asks for.
        def run_aggregate(function, column)
          executor!.aggregate(self, function, column)
        end
      end
    end
  end
end
