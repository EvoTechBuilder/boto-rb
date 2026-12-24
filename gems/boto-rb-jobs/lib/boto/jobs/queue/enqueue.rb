# frozen_string_literal: true

module Boto
  module Jobs
    class Queue
      # Writes one job. With scheduled_for, the (job, scheduled_for) slot is taken once: a repeat does nothing.
      class Enqueue
        ON_CONFLICT = " ON CONFLICT (job, scheduled_for) DO NOTHING"

        def initialize(pool, clock)
          @pool = pool
          @clock = clock
        end

        def call(job:, params:, queue:, priority: 0, wait: 0, run_at: nil, scheduled_for: nil, again: false)
          binds = [job, queue, priority, params, run_at || (@clock.now + wait.ceil), scheduled_for, again ? 1 : 0]
          return insert(binds) if scheduled_for.nil?

          insert_once(binds)
        end

        private

        def insert(binds)
          @pool.insert("#{statement}#{returning}", binds)
        end

        # PostgreSQL returns no row on a conflict, so the id is nil. SQLite reports the rows changed, and the id is
        # read back through the slot, which is unique.
        def insert_once(binds)
          return @pool.insert("#{statement}#{ON_CONFLICT} RETURNING id", binds) if postgres?
          return nil if @pool.execute("#{statement}#{ON_CONFLICT}", binds).zero?

          @pool.select_column("SELECT id FROM boto_jobs WHERE job = #{Sql.mark(@pool, 1)} " \
                              "AND scheduled_for = #{Sql.mark(@pool, 2)}", [binds[0], binds[5]]).first
        end

        def statement
          "INSERT INTO boto_jobs (job, queue, priority, params, status, run_at, created_at, scheduled_for, again) " \
            "VALUES (#{Sql.marks(@pool, 1, 4)}, 'queued', #{Sql.mark(@pool, 5)}, #{@clock.sql}, " \
            "#{Sql.mark(@pool, 6)}, #{Sql.mark(@pool, 7)})"
        end

        # SQLite gives the last row id from the driver, so only PostgreSQL asks for it in the statement.
        def returning = postgres? ? " RETURNING id" : ""

        def postgres? = @pool.dialect.name == :postgres
      end
    end
  end
end
