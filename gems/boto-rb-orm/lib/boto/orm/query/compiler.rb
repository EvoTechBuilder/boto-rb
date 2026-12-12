# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # Turns a Query into [sql, binds] with one buffer and one binds Array per compile. Values are always binds.
      class Compiler
        include Keywords

        attr_reader :dialect

        def initialize(query)
          @query = query
          @clauses = query.clauses
          @dialect = query.dialect
          # No capacity: argument, its kwargs Hash would cost two objects per compile; the buffer grows by realloc, not by objects.
          @buffer = String.new
          @binds = []
        end

        def compile_select
          @buffer << SELECT_KEYWORD
          write_columns
          @buffer << FROM_KEYWORD
          write_table_and_where
          write_order
          write_bound(LIMIT_KEYWORD, @clauses.limit_value)
          write_bound(OFFSET_KEYWORD, @clauses.offset_value)
          finish
        end

        def compile_count
          @buffer << COUNT_KEYWORD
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
          @query.require_where!
          @buffer << DELETE_KEYWORD
          write_table_and_where
          finish
        end

        def <<(text)
          @buffer << text
          self
        end

        def quote(name)
          @dialect.quote(name)
        end

        def bind(value)
          @binds << value
          @dialect.placeholder(@binds.size)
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

        def finish
          [@buffer, @binds]
        end

        def write_columns
          columns = @clauses.columns
          return @buffer << ALL_COLUMNS if columns.nil?

          write_list(columns, COMMA) { |name| @buffer << quote(name) }
        end

        def write_table_and_where
          @buffer << quote(@query.table)
          write_where
        end

        def write_where
          return if @clauses.wheres.empty?

          @buffer << WHERE_KEYWORD
          write_list(@clauses.wheres, AND_KEYWORD) { |condition| condition.write_to(self) }
        end

        def write_order
          return if @clauses.orders.empty?

          @buffer << ORDER_KEYWORD
          write_list(@clauses.orders, COMMA) { |order| @buffer << quote(order.column_name) << order.direction_sql }
        end

        def write_bound(keyword, value)
          return if value.nil?

          @buffer << keyword << bind(value)
        end
      end
    end
  end
end
