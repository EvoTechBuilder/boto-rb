# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # The join steps. Each one adds a Join to the clauses, and the compiler writes them in the order of the steps.
      module Joining
        def joins(table, on:, as: nil) = add_join(:inner, table, as, on)
        def left_joins(table, on:, as: nil) = add_join(:left, table, as, on)
        def right_joins(table, on:, as: nil) = add_join(:right, table, as, on)
        def full_joins(table, on:, as: nil) = add_join(:full, table, as, on)
        def cross_joins(table, as: nil) = add_join(:cross, table, as, nil)

        # The one way a join enters the query. The Repository (task 11) builds the ON of a relation and calls it with
        # that condition: the ON is ready here, so nothing about relations reaches this file.
        def add_join(kind, table, as, condition)
          dialect.check_join!(kind)
          joined = as || table
          validate_join!(kind, table, joined, condition)
          join = Join.new(kind: kind, table: table, alias: joined, condition: condition)
          with_clauses(joins: (clauses.joins + [join]).freeze)
        end

        # A delete or update would not say which joined table it touches, so it is refused before any SQL.
        def refuse_joined!(action)
          return if clauses.joins.empty?

          raise ArgumentError, "#{action} takes no join: it would not say which joined table it touches"
        end

        private

        def validate_join!(kind, table, joined, condition)
          raise ArgumentError, "join table must be a Symbol, got #{table.inspect}" unless table.is_a?(Symbol)
          raise ArgumentError, "join as: must be a Symbol, got #{joined.inspect}" unless joined.is_a?(Symbol)

          refuse_repeated_alias!(joined)
          return if kind == :cross
          return if condition.is_a?(Expression)

          raise ArgumentError, "#{kind} join needs an Expression as on:, got #{condition.inspect}"
        end

        # An auto-join or a second use of the table needs as:, which is what makes its name different.
        def refuse_repeated_alias!(joined)
          return unless [table, *clauses.joins.map(&:alias)].include?(joined)

          raise ArgumentError, "#{joined} is already in the query: give this join another name with as:"
        end
      end
    end
  end
end
