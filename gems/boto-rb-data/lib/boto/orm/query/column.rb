# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # A column of a query (`query[:title]`). Its operators build conditions; they do not compare Columns in Ruby.
      class Column
        include Operators

        WILDCARD = "%"

        attr_reader :name

        def initialize(name:, dialect:)
          @name = name
          @dialect = dialect
          freeze
        end

        def target = name

        def like(pattern) = Expression::Pattern.new(name, pattern, case_insensitive: false)
        def ilike(pattern) = Expression::Pattern.new(name, pattern, case_insensitive: true)
        def contains(text) = ilike("#{WILDCARD}#{escape(text)}#{WILDCARD}")
        def starts_with(text) = ilike("#{escape(text)}#{WILDCARD}")
        def +(other) = increment(Expression::Increment::PLUS_SQL, other)
        def -(other) = increment(Expression::Increment::MINUS_SQL, other)

        # Aggregates of this column, for `having` and `order`; they compare and sort like a Column does.
        def sum = aggregate(:sum)
        def average = aggregate(:average)
        def minimum = aggregate(:minimum)
        def maximum = aggregate(:maximum)
        def count = aggregate(:count)

        private

        def aggregate(function) = Expression::Aggregate.new(column_name: name, function: function)

        def increment(operator_sql, amount)
          raise ArgumentError, "+ and - take a Numeric, got #{amount.inspect}" unless amount.is_a?(Numeric)

          Expression::Increment.new(name, operator_sql, amount)
        end

        def escape(text)
          @dialect.escape_like(text)
        end
      end
    end
  end
end
