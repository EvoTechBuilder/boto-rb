# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # A column of a query (`query[:title]`). Its operators build conditions; they do not compare Columns in Ruby.
      # `==` is intentional: a Column is not meant as a Hash key or for Array#include?.
      class Column
        EQUAL_SQL = " = "
        NOT_EQUAL_SQL = " <> "
        LESS_SQL = " < "
        LESS_OR_EQUAL_SQL = " <= "
        GREATER_SQL = " > "
        GREATER_OR_EQUAL_SQL = " >= "
        WILDCARD = "%"
        # An empty IN list matches nothing; `1 = 0` keeps the SQL valid and the binds empty.
        FALSE_SQL = "1 = 0"

        attr_reader :name

        def initialize(name:, dialect:)
          @name = name
          @dialect = dialect
          freeze
        end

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

          Expression::Membership.new(name, list)
        end

        def null = Expression::NullCheck.new(name, negated: false)
        def not_null = Expression::NullCheck.new(name, negated: true)
        def like(pattern) = Expression::Pattern.new(name, pattern, case_insensitive: false)
        def ilike(pattern) = Expression::Pattern.new(name, pattern, case_insensitive: true)
        def contains(text) = ilike("#{WILDCARD}#{escape(text)}#{WILDCARD}")
        def starts_with(text) = ilike("#{escape(text)}#{WILDCARD}")
        def +(amount) = increment(Expression::Increment::PLUS_SQL, amount)
        def -(amount) = increment(Expression::Increment::MINUS_SQL, amount)
        def asc = Order.new(column_name: name, direction_sql: Order::ASCENDING)
        def desc = Order.new(column_name: name, direction_sql: Order::DESCENDING)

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
          Expression::Comparison.new(name, operator_sql, other)
        end

        def increment(operator_sql, amount)
          raise ArgumentError, "+ and - take a Numeric, got #{amount.inspect}" unless amount.is_a?(Numeric)

          Expression::Increment.new(name, operator_sql, amount)
        end

        def compare_ordered(operator_sql, other)
          raise ArgumentError, "use == nil for IS NULL, got #{other.inspect} for #{operator_sql.strip}" if other.nil?

          compare(operator_sql, other)
        end

        def within(range)
          raise ArgumentError, "a range needs at least one end: #{range.inspect}" if range.begin.nil? && range.end.nil?
          return Expression::Between.new(name, range.begin, range.end) if closed_inclusive?(range)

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

        def escape(text)
          @dialect.escape_like(text)
        end
      end
    end
  end
end
