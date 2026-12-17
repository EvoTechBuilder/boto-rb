# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # The comparisons and the ordering of a Column and of an aggregate: both name their left side as `target`, which
      # the expressions write into the SQL (a column name is quoted, an aggregate writes its own call).
      module Operators
        EQUAL_SQL = " = "
        NOT_EQUAL_SQL = " <> "
        LESS_SQL = " < "
        LESS_OR_EQUAL_SQL = " <= "
        GREATER_SQL = " > "
        GREATER_OR_EQUAL_SQL = " >= "
        # An empty IN list matches nothing; `1 = 0` keeps the SQL valid and the binds empty.
        FALSE_SQL = "1 = 0"

        # `==` is intentional: these are not compared in Ruby, they build conditions.
        def ==(other)
          return null if other.nil?

          compare(EQUAL_SQL, other)
        end

        def !=(other)
          return not_null if other.nil?

          compare(NOT_EQUAL_SQL, other)
        end

        def <(other) = compare_ordered(LESS_SQL, other)
        def <=(other) = compare_ordered(LESS_OR_EQUAL_SQL, other)
        def >(other) = compare_ordered(GREATER_SQL, other)
        def >=(other) = compare_ordered(GREATER_OR_EQUAL_SQL, other)

        def in(values)
          list = values.to_a
          return Expression::Raw.new(FALSE_SQL, []) if list.empty?

          Expression::Membership.new(target, list)
        end

        def null = Expression::NullCheck.new(target, negated: false)
        def not_null = Expression::NullCheck.new(target, negated: true)
        def asc = Order.new(column_name: target, direction_sql: Order::ASCENDING)
        def desc = Order.new(column_name: target, direction_sql: Order::DESCENDING)

        # `where(column: value)`: nil is IS NULL, Array is IN, Range is BETWEEN or bounds, the rest is `=`.
        def match(value)
          case value
          when nil then null
          when Array then self.in(value)
          when Range then within(value)
          else self == value
          end
        end

        private

        def compare(operator_sql, other)
          Expression::Comparison.new(target, operator_sql, other)
        end

        def compare_ordered(operator_sql, other)
          raise ArgumentError, "use == nil for IS NULL, got #{other.inspect} for #{operator_sql.strip}" if other.nil?

          compare(operator_sql, other)
        end

        def within(range)
          raise ArgumentError, "a range needs at least one end: #{range.inspect}" if range.begin.nil? && range.end.nil?
          return Expression::Between.new(target, range.begin, range.end) if closed_inclusive?(range)

          bounds(range).reduce { |left, right| Expression::Junction.new(Expression::Junction::AND_SQL, left, right) }
        end

        def closed_inclusive?(range)
          !range.begin.nil? && !range.end.nil? && !range.exclude_end?
        end

        def bounds(range)
          conditions = []
          conditions << compare(GREATER_OR_EQUAL_SQL, range.begin) unless range.begin.nil?
          conditions << compare(range.exclude_end? ? LESS_SQL : LESS_OR_EQUAL_SQL, range.end) unless range.end.nil?
          conditions
        end
      end
    end
  end
end
