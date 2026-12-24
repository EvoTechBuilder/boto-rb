# frozen_string_literal: true

module Boto
  module Jobs
    class Scheduler
      # The boto_job_schedules rows: one per job, with the expression it runs and the last slot settled. Plain SQL with
      # placeholders from the dialect, the same on SQLite and PostgreSQL.
      class Ledger
        def initialize(pool)
          @pool = pool
        end

        # A new job or a new expression starts from now; a row with the same expression is left alone.
        def register(job, expression, now)
          @pool.execute("INSERT INTO boto_job_schedules (job, expression, last_slot, created_at) " \
                        "VALUES (#{mark(1)}, #{mark(2)}, #{mark(3)}, #{mark(4)}) " \
                        "ON CONFLICT (job) DO UPDATE SET expression = excluded.expression, " \
                        "last_slot = excluded.last_slot WHERE boto_job_schedules.expression <> excluded.expression",
                        [job, expression, now, now])
        end

        def last_slot(job)
          @pool.select_column("SELECT last_slot FROM boto_job_schedules WHERE job = #{mark(1)}", [job]).first
        end

        # Only moves forward: a slot that another replica already settled is never written back.
        def advance(job, slot)
          @pool.execute("UPDATE boto_job_schedules SET last_slot = #{mark(1)} " \
                        "WHERE job = #{mark(2)} AND last_slot < #{mark(3)}", [slot, job, slot])
        end

        private

        def mark(index) = @pool.dialect.placeholder(index)
      end
    end
  end
end
