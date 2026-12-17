# frozen_string_literal: true

module Boto
  module Orm
    # Immutable query builder: every step returns a new Query, and only the finals (all, first, count, ...) reach the executor.
    class Query
      include Executing
      include Aggregating
      include Steps
      include Grouping
      include Joining

      attr_reader :table, :dialect, :clauses, :joiner

      # joiner turns a join's name into its table, alias, ON and target (the Repository's relations); nil for the pool.
      def initialize(table:, dialect:, column: nil, executor: nil, clauses: Clauses::EMPTY, joiner: nil)
        raise ArgumentError, "table must be a Symbol, got #{table.inspect}" unless table.is_a?(Symbol)

        @table = table
        @dialect = dialect
        @column = column
        @executor = executor
        @clauses = clauses
        @joiner = joiner
        freeze
      end

      # The joined repository a column of this query belongs to; nil for the query's own table.
      def target_of(qualified)
        clauses.joins.find { it.alias == qualified.table }&.target
      end

      # query[:column], or query[:alias, :column] for a column of a joined table.
      def [](name, member = nil)
        Column.new(name: resolve(member.nil? ? name : [name, member]), dialect: dialect)
      end

      def where(expression = nil, **filters)
        with_clauses(wheres: (clauses.wheres + conditions_for(expression, filters)).freeze)
      end

      def order(*items)
        with_clauses(orders: (clauses.orders + items.map { order_for(it) }).freeze)
      end

      def select(*names)
        raise ArgumentError, "select needs at least one column" if names.empty?

        with_clauses(columns: names.map { resolve(it) }.freeze)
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
      def update_sql(values) = Compiler.new(self).compile_update(values)

      # A delete or update without a filter would touch every row, so it is refused before any SQL or executor call.
      def require_where!(action)
        refuse_joined!(action)
        return unless clauses.wheres.empty?

        raise ArgumentError, "#{action} needs a where: without one it would touch every row"
      end

      def require_update!(values)
        require_where!("update")
        raise ArgumentError, "update needs at least one value" if values.empty?
      end

      # Column name of a Symbol (or of the repository's member), or a Qualified for [alias, column]: the one place
      # names are checked for every final.
      def resolve(name)
        return resolve_qualified(name) if name.is_a?(Array)

        resolve_member(name)
      end

      private

      def resolve_member(name)
        return @column.call(name) unless @column.nil?
        return name if name.is_a?(Symbol)

        raise ArgumentError, "column name must be a Symbol, got #{name.inspect}"
      end

      # The query's own table is checked by the entity, as query[:col] is. A joined column is checked by its join's
      # target when the SQL is compiled: its ON may name it before the join is in the query.
      def resolve_qualified(pair)
        unless valid_pair?(pair)
          raise ArgumentError, "a joined column is [alias, column] of Symbols, got #{pair.inspect}"
        end

        column = pair[0] == table ? resolve_member(pair[1]) : symbol_member(pair[1])
        Qualified.new(table: pair[0], column: column)
      end

      def symbol_member(name)
        return name if name.is_a?(Symbol)

        raise ArgumentError, "column name must be a Symbol, got #{name.inspect}"
      end

      def valid_pair?(pair)
        pair.size == 2 && pair[0].is_a?(Symbol)
      end

      def with_clauses(**changes)
        self.class.new(table: table, dialect: dialect, column: @column, executor: @executor,
                       clauses: clauses.with(**changes), joiner: @joiner)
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

      def validate_count(count)
        return count if count.is_a?(Integer) && count >= 0

        raise ArgumentError, "expected an Integer >= 0, got #{count.inspect}"
      end
    end
  end
end
