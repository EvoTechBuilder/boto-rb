# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # The finals: each one hands this query to the executor injected by the Repository (or the pool).
      module Executing
        # Anonymous ** forwards without a Hash; only the includes step builds the merged options.
        def all(**)
          refuse_grouped!("all")
          return executor!.all(self, **) if clauses.includes.empty?

          executor!.all(self, **with_includes(**))
        end

        def first(**)
          refuse_grouped!("first")
          return executor!.first(limit(1), **) if clauses.includes.empty?

          executor!.first(limit(1), **with_includes(**))
        end

        # The orders are inverted, so the first row of the reversed query is the last row of this one.
        def last(**)
          refuse_grouped!("last")
          return executor!.first(last_query, **) if clauses.includes.empty?

          executor!.first(last_query, **with_includes(**))
        end

        # One name gives a flat Array; several give one Array per row, in the order of the names.
        def values(*names)
          raise ArgumentError, "values needs at least one column" if names.empty?

          query = select(*names)
          query.refuse_values_outside_group!
          rows = executor!.values(query)
          names.size == 1 ? rows.map(&:first) : rows
        end

        def exists?
          refuse_grouped!("exists?")
          executor!.exists?(self)
        end

        def delete
          refuse_grouped!("delete")
          require_where!("delete")
          executor!.delete(self)
        end

        def update(**values)
          refuse_grouped!("update")
          require_update!(values)
          executor!.update(self, values)
        end

        private

        def executor!
          return @executor unless @executor.nil?

          raise Error, "this query has no executor"
        end

        # The includes of the step joined with the ones of the final call, each named once.
        def with_includes(**options)
          options.merge(includes: (clauses.includes + Array(options[:includes])).uniq.freeze)
        end

        def last_query
          refuse_window!
          with_clauses(orders: last_orders, limit_value: 1)
        end

        # Without an order, the id decides, as the executor names it; the pool has none and refuses.
        def last_orders
          return clauses.orders.map(&:reversed).freeze unless clauses.orders.empty?

          [Order.new(column_name: executor!.id_column, direction_sql: Order::DESCENDING)].freeze
        end

        # limit and offset pick the rows before the order is applied, so inverting the order would change them.
        def refuse_window!
          return if clauses.limit_value.nil? && clauses.offset_value.nil?

          raise ArgumentError, "last takes no limit or offset: inverting the order would change the rows"
        end
      end
    end
  end
end
