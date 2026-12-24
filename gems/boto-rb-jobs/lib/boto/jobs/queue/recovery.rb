# frozen_string_literal: true

module Boto
  module Jobs
    class Queue
      # The sweeps that keep the queue moving: jobs whose process went silent, and old finished rows.
      class Recovery
        STALE_AFTER = 300
        MAX_DEATHS = 3
        PRUNE_AFTER = 7 * 86_400
        PRUNE_LIMIT = 1000

        def initialize(pool, clock: DatabaseClock.new(pool))
          @pool = pool
          @clock = clock
        end

        # One UPDATE: a row only matches while it is still running, so two sweeps never count the same death twice.
        def recover(stale_after: STALE_AFTER, max_deaths: MAX_DEATHS)
          @pool.execute(recover_statement, [max_deaths, max_deaths, ProcessDied.name, stale_after])
        end

        def prune(older_than: PRUNE_AFTER, limit: PRUNE_LIMIT)
          @pool.execute("DELETE FROM boto_jobs WHERE id IN (SELECT id FROM boto_jobs " \
                        "WHERE status IN ('completed', 'discarded') AND finished_at < #{@clock.sql} - #{mark(1)} " \
                        "ORDER BY finished_at LIMIT #{mark(2)})", [older_than, limit])
        end

        private

        # The death limit is written twice, each with its own placeholder: SQLite's "?" is positional.
        def recover_statement
          "UPDATE boto_jobs SET deaths = deaths + 1, attempts = attempts - 1, owner = NULL, heartbeat_at = NULL, " \
            "run_at = #{@clock.sql}, " \
            "status = CASE WHEN deaths + 1 >= #{mark(1)} THEN 'failed' ELSE 'queued' END, " \
            "finished_at = CASE WHEN deaths + 1 >= #{mark(2)} THEN #{@clock.sql} ELSE NULL END, " \
            "error_class = #{mark(3)}, error_code = NULL, error_location = NULL " \
            "WHERE status = 'running' AND heartbeat_at < #{@clock.sql} - #{mark(4)}"
        end

        def mark(index) = Sql.mark(@pool, index)
      end
    end
  end
end
