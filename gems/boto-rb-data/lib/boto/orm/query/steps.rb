# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # Steps added after the first builder. Each one only sets a Clauses field, which the compiler reads
      # when it is set, so a query that never uses them compiles as before.
      module Steps
        def distinct = with_clauses(distinct: true)
      end
    end
  end
end
