# frozen_string_literal: true

module Boto
  module Jobs
    class Queue
      # Shared SQL pieces. Binds go in the order their placeholders appear: SQLite's "?" is positional.
      module Sql
        module_function

        def mark(pool, index) = pool.dialect.placeholder(index)

        def marks(pool, from, count) = Array.new(count) { mark(pool, from + it) }.join(", ")

        def record_columns = Record::COLUMNS.join(", ")

        # The due, queued jobs of one queue whose class is known, in the order they are picked. The queue takes the
        # placeholder `from`, the classes the next ones, then the limit.
        def candidates(pool, clock, jobs:, from:, tail: "")
          limit = from + jobs.size + 1
          "SELECT id FROM boto_jobs WHERE status = 'queued' AND queue = #{mark(pool, from)} " \
            "AND run_at <= #{clock.sql} AND job IN (#{marks(pool, from + 1, jobs.size)}) " \
            "ORDER BY priority, run_at, id LIMIT #{mark(pool, limit)}#{tail}"
        end

        def candidate_binds(queue:, jobs:, limit:) = [queue, *jobs, limit]
      end
    end
  end
end
