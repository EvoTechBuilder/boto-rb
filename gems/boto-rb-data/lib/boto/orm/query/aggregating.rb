# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # The aggregate finals: each one is a single SELECT FUNCTION(column) over the where and distinct of the query.
      # order, limit and offset never reach that SQL, so they do not change the result.
      module Aggregating
        FUNCTION_SQL = { count: "COUNT", sum: "SUM", average: "AVG", minimum: "MIN", maximum: "MAX" }.freeze

        # Without a name it is the row count of the query; with one, COUNT(column) skips the NULLs.
        def count(name = nil)
          return executor!.count(self) if name.nil?

          run_aggregate(:count, name)
        end

        def sum(name) = run_aggregate(:sum, name)
        def average(name) = run_aggregate(:average, name)
        def minimum(name) = run_aggregate(:minimum, name)
        def maximum(name) = run_aggregate(:maximum, name)

        def aggregate_sql(function, column) = Compiler.new(self).compile_aggregate(FUNCTION_SQL.fetch(function), column)

        private

        def run_aggregate(function, name)
          executor!.aggregate(self, function, resolve(name))
        end
      end
    end
  end
end
