# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # Runs the finals for a pool, for callers without a Repository. Rows are Hashes here: this is not the Repository's hot path.
      class Executor
        EMPTY_SUM = 0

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

        # The pool has no relationships to load: the Repository answers true.
        def relations? = false

        # The pool knows no entity, so it has no id to sort `last` by: an order is needed there.
        def id_column
          raise ArgumentError, "last needs an order: the pool has no id to sort by"
        end

        def count(query)
          @pool.select(*query.count_sql).first.first
        end

        def values(query)
          @pool.select(*query.to_sql)
        end

        def column(query)
          @pool.select_column(*query.to_sql)
        end

        # The driver's value as it is: the pool has no column types, so an empty sum is nil here.
        def aggregate(query, function, column)
          rows = @pool.select(*query.aggregate_sql(function, column))
          return ungrouped(rows.first.first, function) unless query.grouped?

          rows.to_h { [Grouping.key_of(it), it.last] }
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

        private

        # SQL sums no rows to NULL; the pool has no column type, so an empty sum is the Integer zero.
        def ungrouped(value, function)
          value.nil? && function == :sum ? EMPTY_SUM : value
        end
      end
    end
  end
end
