# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # Runs the finals for a pool, for callers without a Repository. Rows are Hashes here: this is not the Repository's hot path.
      class Executor
        def initialize(pool)
          @pool = pool
        end

        def all(query)
          columns, rows = @pool.select_with_columns(*query.to_sql)
          rows.map { columns.zip(it).to_h }
        end

        def first(query)
          all(query).first
        end

        def count(query)
          @pool.select(*query.count_sql).first.first
        end

        def values(query)
          @pool.select(*query.to_sql)
        end

        # The driver's value as it is: the pool has no column types, so an empty sum is nil here.
        def aggregate(query, function, column)
          @pool.select(*query.aggregate_sql(function, column)).first.first
        end

        def exists?(query)
          !@pool.select(*query.exists_sql).empty?
        end

        def delete(query)
          @pool.execute(*query.delete_sql)
        end

        def update(query, values)
          @pool.execute(*query.update_sql(values))
        end
      end
    end
  end
end
