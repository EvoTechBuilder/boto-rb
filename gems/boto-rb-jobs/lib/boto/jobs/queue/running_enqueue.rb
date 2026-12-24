# frozen_string_literal: true

module Boto
  module Jobs
    class Queue
      # Writes one job already held by its owner, so no other claim can take it: `job run` starts it at once.
      class RunningEnqueue
        def initialize(pool, clock)
          @pool = pool
          @clock = clock
        end

        # Returns the record as the database holds it. Attempts start at 1: this process is the first run.
        def call(job:, params:, queue:, owner:, again:)
          id = @pool.insert("#{statement}#{returning}", [job, queue, params, owner, again ? 1 : 0])
          read(id)
        end

        private

        def statement
          "INSERT INTO boto_jobs (job, queue, priority, params, status, run_at, created_at, started_at, " \
            "heartbeat_at, owner, attempts, again) VALUES (#{Sql.mark(@pool, 1)}, #{Sql.mark(@pool, 2)}, 0, " \
            "#{Sql.mark(@pool, 3)}, 'running', #{now}, #{now}, #{now}, #{now}, #{Sql.mark(@pool, 4)}, 1, " \
            "#{Sql.mark(@pool, 5)})"
        end

        def now = @clock.sql

        def returning = @pool.dialect.name == :postgres ? " RETURNING id" : ""

        def read(id)
          columns, rows = @pool.select_with_columns(
            "SELECT #{Sql.record_columns} FROM boto_jobs WHERE id = #{Sql.mark(@pool, 1)}", [id]
          )
          Record.from_row(columns, rows.first)
        end
      end
    end
  end
end
