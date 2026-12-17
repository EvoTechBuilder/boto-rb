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
          with_clauses(includes: (clauses.includes + names).freeze)
        end

        private

        def require_relations!
          return if executor!.relations?

          raise ArgumentError, "includes needs a Repository: the pool has no relationships to load"
        end
      end
    end
  end
end
