# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # Steps added after the first builder. Each one only sets a Clauses field, which the compiler reads
      # when it is set, so a query that never uses them compiles as before.
      module Steps
        def distinct = with_clauses(distinct: true)

        # Refused here, not at the final: the pool has no relationships, and the mistake shows where it is written.
        def includes(*names)
          require_relations!
          refuse_grouped!("includes")
          with_clauses(includes: (clauses.includes + names).freeze)
        end

        def group(*names)
          raise ArgumentError, "group needs at least one column" if names.empty?

          refuse_group_with_includes!
          with_clauses(groups: (clauses.groups + names.map { resolve(it) }).freeze)
        end

        # A condition on aggregates; several add up with AND, as where does.
        def having(expression)
          raise ArgumentError, "having needs a group: without one there is no aggregate" unless grouped?

          require_having_condition!(expression)
          with_clauses(havings: (clauses.havings + [expression]).freeze)
        end

        private

        def require_relations!
          return if executor!.relations?

          raise ArgumentError, "includes needs a Repository: the pool has no relationships to load"
        end

        def refuse_group_with_includes!
          return if clauses.includes.empty?

          raise ArgumentError, "group and includes do not mix: a grouped row is not an entity"
        end

        def require_having_condition!(expression)
          return if expression.is_a?(Expression)

          raise ArgumentError, "having needs an Expression, got #{expression.inspect}"
        end
      end
    end
  end
end
