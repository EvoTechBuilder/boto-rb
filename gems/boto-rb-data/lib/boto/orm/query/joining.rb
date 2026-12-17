# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # The join steps. Each one adds a Join to the clauses, and the compiler writes them in the order of the steps.
      module Joining
        def joins(table, on: nil, as: nil) = join_step(:inner, table, on, as)
        def left_joins(table, on: nil, as: nil) = join_step(:left, table, on, as)
        def right_joins(table, on: nil, as: nil) = join_step(:right, table, on, as)
        def full_joins(table, on: nil, as: nil) = join_step(:full, table, on, as)
        def cross_joins(table, as: nil) = join_step(:cross, table, nil, as)

        # With a joiner (the Repository), it turns the name into the table, alias, ON and target; the pool has none.
        def join_step(kind, table, on, as)
          return add_join(kind, table, as, on, nil) if joiner.nil?

          table, joined, condition, target = joiner.call(self, kind, table, on, as)
          add_join(kind, table, joined, condition, target)
        end

        # The one way a join enters the query. The ON is ready here: a joiner has already built it.
        def add_join(kind, table, as, condition, target)
          dialect.check_join!(kind)
          joined = as || table
          validate_join!(kind, table, joined, condition)
          join = Join.new(kind: kind, table: table, alias: joined, condition: condition, target: target)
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
