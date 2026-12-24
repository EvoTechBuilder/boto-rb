# frozen_string_literal: true

module Boto
  module Jobs
    class Queue
      # Back to the queue, ready now, with the attempts and deaths counted again. Only a failed job moves: the status
      # is part of the UPDATE, so a job that changed in between is left alone.
      class Requeue
        def initialize(pool, clock)
          @pool = pool
          @clock = clock
        end

        def call(id)
          @pool.execute(
            "UPDATE boto_jobs SET status = 'queued', run_at = #{@clock.sql}, attempts = 0, deaths = 0, " \
            "owner = NULL, heartbeat_at = NULL, started_at = NULL, finished_at = NULL, error_class = NULL, " \
            "error_code = NULL, error_location = NULL WHERE id = #{Sql.mark(@pool, 1)} AND status = 'failed'", [id]
          ) == 1
        end
      end
    end
  end
end
