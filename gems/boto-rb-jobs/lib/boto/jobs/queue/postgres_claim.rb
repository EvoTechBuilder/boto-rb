# frozen_string_literal: true

module Boto
  module Jobs
    class Queue
      # One UPDATE picks and marks the jobs; SKIP LOCKED lets concurrent workers take different ones. The pick is
      # MATERIALIZED: run again by the planner, it would skip the rows it just locked and take more than the limit.
      class PostgresClaim
        def initialize(pool, clock)
          @pool = pool
          @clock = clock
        end

        def call(queue:, limit:, jobs:, owner:)
          binds = [*Sql.candidate_binds(queue:, jobs:, limit:), owner]
          columns, rows = @pool.select_with_columns(statement(jobs), binds)
          rows.map { Record.from_row(columns, it) }
        end

        private

        def statement(jobs)
          picked = Sql.candidates(@pool, @clock, jobs:, from: 1, tail: " FOR UPDATE SKIP LOCKED")
          "WITH picked AS MATERIALIZED (#{picked}) " \
            "UPDATE boto_jobs SET status = 'running', owner = #{Sql.mark(@pool, jobs.size + 3)}, " \
            "started_at = #{@clock.sql}, heartbeat_at = #{@clock.sql}, attempts = attempts + 1 " \
            "WHERE id IN (SELECT id FROM picked) RETURNING #{Sql.record_columns}"
        end
      end
    end
  end
end
