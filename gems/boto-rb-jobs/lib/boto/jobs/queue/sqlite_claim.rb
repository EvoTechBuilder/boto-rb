# frozen_string_literal: true

module Boto
  module Jobs
    class Queue
      # The pool's transaction is BEGIN IMMEDIATE, so the select and the update cannot interleave with another worker.
      class SqliteClaim
        def initialize(pool, clock)
          @pool = pool
          @clock = clock
        end

        def call(queue:, limit:, jobs:, owner:)
          @pool.transaction { take(queue:, limit:, jobs:, owner:) }
        end

        private

        def take(queue:, limit:, jobs:, owner:)
          ids = @pool.select_column(Sql.candidates(@pool, @clock, jobs:, from: 1),
                                    Sql.candidate_binds(queue:, jobs:, limit:))
          return [] if ids.empty?

          mark_running(owner, ids)
          columns, rows = @pool.select_with_columns(
            "SELECT #{Sql.record_columns} FROM boto_jobs WHERE owner = #{Sql.mark(@pool, 1)} " \
            "AND id IN (#{Sql.marks(@pool, 2, ids.size)})", [owner, *ids]
          )
          rows.map { Record.from_row(columns, it) }
        end

        def mark_running(owner, ids)
          @pool.execute(
            "UPDATE boto_jobs SET status = 'running', owner = #{Sql.mark(@pool, 1)}, started_at = #{@clock.sql}, " \
            "heartbeat_at = #{@clock.sql}, attempts = attempts + 1 " \
            "WHERE status = 'queued' AND id IN (#{Sql.marks(@pool, 2, ids.size)})", [owner, *ids]
          )
        end
      end
    end
  end
end
