# frozen_string_literal: true

module Boto
  module Orm
    # Immutable query builder: every step returns a new Query, and only the finals (all, first, count, ...) reach the executor.
    class Query
      include Executing

      attr_reader :table, :dialect, :clauses

      def initialize(table:, dialect:, column: nil, executor: nil, clauses: Clauses::EMPTY)
        raise ArgumentError, "table must be a Symbol, got #{table.inspect}" unless table.is_a?(Symbol)

        @table = table
        @dialect = dialect
        @column = column
        @executor = executor
        @clauses = clauses
        freeze
      end

      def [](name)
        Column.new(name: resolve(name), dialect: dialect)
      end

      def where(expression = nil, **filters)
        with_clauses(wheres: (clauses.wheres + conditions_for(expression, filters)).freeze)
      end

      def order(*items)
        with_clauses(orders: (clauses.orders + items.map { order_for(_1) }).freeze)
      end

      def select(*names)
        raise ArgumentError, "select needs at least one column" if names.empty?

        with_clauses(columns: names.map { resolve(_1) }.freeze)
      end

      def limit(count)
        with_clauses(limit_value: validate_count(count))
      end

      def offset(count)
        with_clauses(offset_value: validate_count(count))
      end

      def sql(fragment, *binds)
        Expression::Raw.new(fragment, binds)
      end

      def to_sql = Compiler.new(self).compile_select
      def count_sql = Compiler.new(self).compile_count
      def exists_sql = Compiler.new(self).compile_exists
      def delete_sql = Compiler.new(self).compile_delete

      # A delete without a filter would empty the table, so it is refused before any SQL or executor call.
      def require_where!
        return unless clauses.wheres.empty?

        raise ArgumentError, "delete needs a where; to delete every row, call delete with an explicit condition"
      end

      private

      def with_clauses(**changes)
        self.class.new(table: table, dialect: dialect, column: @column, executor: @executor, clauses: clauses.with(**changes))
      end

      def conditions_for(expression, filters)
        return filter_conditions(filters) if expression.nil?

        raise ArgumentError, "where takes a condition or filters, not both" unless filters.empty?
        raise ArgumentError, "where needs an Expression, got #{expression.inspect}" unless expression.is_a?(Expression)

        [expression]
      end

      def filter_conditions(filters)
        raise ArgumentError, "where needs a condition or filters" if filters.empty?

        filters.map { |name, value| self[name].match(value) }
      end

      def order_for(item)
        return Order.new(column_name: resolve(item), direction_sql: Order::ASCENDING) if item.is_a?(Symbol)
        return item if item.is_a?(Order)

        raise ArgumentError, "order takes a Symbol or a column's asc/desc, got #{item.inspect}"
      end

      def resolve(name)
        return @column.call(name) unless @column.nil?
        return name if name.is_a?(Symbol)

        raise ArgumentError, "column name must be a Symbol, got #{name.inspect}"
      end

      def validate_count(count)
        return count if count.is_a?(Integer) && count >= 0

        raise ArgumentError, "expected an Integer >= 0, got #{count.inspect}"
      end
    end
  end
end
