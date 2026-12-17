# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # Turns a Query into [sql, binds] with one buffer and one binds Array per compile. Values are always binds.
      class Compiler
        include Keywords
        include Joins

        attr_reader :dialect

        def initialize(query)
          @query = query
          @clauses = query.clauses
          @dialect = query.dialect
          # No capacity: argument, its kwargs Hash would cost two objects per compile; the buffer grows by realloc, not by objects.
          @buffer = String.new
          @binds = []
          # nil until the joins are written: a column may name only the joins before its ON, see Joins#check_alias!.
          @visible_joins = nil
        end

        def compile_select
          @buffer << SELECT_KEYWORD
          @buffer << DISTINCT_KEYWORD if @clauses.distinct
          write_columns
          @buffer << FROM_KEYWORD
          write_table_and_where
          write_group
          write_having
          write_order
          write_bound(LIMIT_KEYWORD, @clauses.limit_value)
          write_bound(OFFSET_KEYWORD, @clauses.offset_value)
          finish
        end

        def compile_count
          return compile_distinct_count if @clauses.distinct

          @buffer << COUNT_KEYWORD
          write_table_and_where
          finish
        end

        # DISTINCT goes inside the call, so SUM(DISTINCT col) adds each value once; there is no ORDER, LIMIT or OFFSET.
        # With a group the aggregate is one row per group (see compile_grouped_aggregate).
        def compile_aggregate(function_sql, column)
          return compile_grouped_aggregate(function_sql, column) unless @clauses.groups.empty?

          @buffer << SELECT_KEYWORD << function_sql << CALL_OPEN
          @buffer << DISTINCT_KEYWORD if @clauses.distinct
          write_column(column) << CALL_CLOSE << FROM_KEYWORD
          write_table_and_where
          finish
        end

        def compile_exists
          @buffer << EXISTS_KEYWORD
          write_table_and_where
          @buffer << LIMIT_ONE_SQL
          finish
        end

        def compile_delete
          @query.require_where!("delete")
          @buffer << DELETE_KEYWORD
          write_table_and_where
          finish
        end

        # SET is written before WHERE, so the binds of the values come first, in the order of the placeholders.
        def compile_update(values)
          @query.require_update!(values)
          @buffer << UPDATE_KEYWORD << quote(@query.table) << SET_KEYWORD
          write_assignments(values)
          write_where
          finish
        end

        def <<(text)
          @buffer << text
          self
        end

        def quote(name)
          @dialect.quote(name)
        end

        # A relative value is not a bind: it is only written as the value of an update.
        def bind(value)
          if value.is_a?(Expression::Increment)
            raise ArgumentError, "column + or - only works as the value of update, not in a where"
          end

          @binds << value
          @dialect.placeholder(@binds.size)
        end

        # A name is quoted; an aggregate writes its own call, SUM("total"). Returns the compiler, so a caller can chain <<.
        def write_target(target)
          if target.is_a?(Expression::Aggregate)
            target.write_to(self)
          else
            write_column(target)
          end
          self
        end

        # The name of a column as the SQL writes it: quoted alone, or qualified by its table once a join is in the query.
        def write_column(name)
          @buffer << column_sql(name)
          self
        end

        # A flag instead of each_with_index: passing the index through a block that yields allocates per call.
        def write_list(items, separator)
          first = true
          items.each do |item|
            @buffer << separator unless first
            first = false
            yield item
          end
        end

        private

        # COUNT(DISTINCT col) skips NULLs, so a count of distinct rows counts the rows of a DISTINCT subquery.
        def compile_distinct_count
          @buffer << COUNT_DISTINCT_KEYWORD
          write_columns
          @buffer << FROM_KEYWORD
          write_table_and_where
          @buffer << DISTINCT_COUNT_END
          finish
        end

        # One row per group: the group columns, then the aggregate. The order and the window of the query are kept,
        # since they choose which groups come back. A nil column is COUNT(*), which has no DISTINCT.
        def compile_grouped_aggregate(function_sql, column)
          @buffer << SELECT_KEYWORD
          write_list(@clauses.groups, COMMA) { |name| write_column(name) }
          @buffer << COMMA << function_sql << CALL_OPEN
          write_aggregated(column)
          @buffer << CALL_CLOSE << FROM_KEYWORD
          write_table_and_where
          write_group
          write_having
          write_order
          write_bound(LIMIT_KEYWORD, @clauses.limit_value)
          write_bound(OFFSET_KEYWORD, @clauses.offset_value)
          finish
        end

        def write_aggregated(column)
          if column.nil?
            raise ArgumentError, "count of groups with distinct needs a column" if @clauses.distinct

            @buffer << ALL_COLUMNS
          else
            @buffer << DISTINCT_KEYWORD if @clauses.distinct
            write_column(column)
          end
        end

        def finish
          [@buffer, @binds]
        end

        def write_columns
          columns = @clauses.columns
          return write_all_columns if columns.nil?

          write_list(columns, COMMA) { |name| write_column(name) }
        end

        # With a join, `*` would take the columns of every table, so the query names its own table.
        def write_all_columns
          return @buffer << ALL_COLUMNS if @clauses.joins.empty?

          @buffer << quote(@query.table) << ALL_OF_TABLE_SQL
        end

        def write_table_and_where
          @buffer << quote(@query.table)
          write_joins
          write_where
        end

        # Names pass through the query's resolver, so a repository refuses a name its entity does not declare.
        def write_assignments(values)
          first = true
          values.each do |name, value|
            @buffer << COMMA unless first
            first = false
            @buffer << quote(@query.resolve(name)) << ASSIGN_SQL
            write_assigned(value)
          end
        end

        def write_assigned(value)
          return value.write_to(self) if value.is_a?(Expression::Increment)

          @buffer << bind(value)
        end

        def write_where
          return if @clauses.wheres.empty?

          @buffer << WHERE_KEYWORD
          write_list(@clauses.wheres, AND_KEYWORD) { |condition| condition.write_to(self) }
        end

        def write_group
          return if @clauses.groups.empty?

          @buffer << GROUP_KEYWORD
          write_list(@clauses.groups, COMMA) { |name| write_column(name) }
        end

        def write_having
          return if @clauses.havings.empty?

          @buffer << HAVING_KEYWORD
          write_list(@clauses.havings, AND_KEYWORD) { |condition| condition.write_to(self) }
        end

        def write_order
          return if @clauses.orders.empty?

          @buffer << ORDER_KEYWORD
          write_list(@clauses.orders, COMMA) { |order| write_target(order.column_name) << order.direction_sql }
        end

        def write_bound(keyword, value)
          return if value.nil?

          @buffer << keyword << bind(value)
        end
      end
    end
  end
end
