# frozen_string_literal: true

module Boto
  module Jobs
    class Monitor
      # The picture of the queue the panel shows, read from the database of the jobs. `pool` is a callable: the pool is
      # looked up at the read, because the telemetry may start before the database plugin.
      class Snapshot
        LIMIT = 50

        def initialize(pool:, queues:, schedules:, batch_names:)
          @pool = pool
          @queues = queues
          @schedules = schedules
          @batch_names = batch_names
        end

        def call(mask:)
          connection = @pool.call
          now = DatabaseClock.new(connection).now
          params = Params.new(mask)
          jobs = Jobs.new(pool: connection, params:, batch_names: @batch_names, limit: LIMIT)
          { at: Reads.iso(now), queues: queues(connection, now), running: jobs.running, scheduled: jobs.scheduled(now),
            schedules: schedules(now), failed: jobs.failed,
            batches: Batches.new(pool: connection, params:, limit: LIMIT).call }
        end

        private

        # The ready jobs (run_at reached) of each declared queue: a queue with none shows 0 and nil.
        def queues(pool, now)
          rows = Reads.rows(pool, ["queue", "COUNT(*) AS waiting", "MIN(run_at) AS oldest"],
                            "FROM boto_jobs WHERE status = 'queued' AND run_at <= #{Queue::Sql.mark(pool, 1)} " \
                            "GROUP BY queue", [now])
          by_queue = rows.to_h { [it[:queue], it] }
          @queues.map { |name| queue_item(name, by_queue[name], now) }
        end

        def queue_item(name, row, now)
          { queue: name, waiting: row ? row[:waiting] : 0, oldest_seconds: row && (now - row[:oldest]) }
        end

        def schedules(now)
          time = Time.at(now)
          @schedules.first(LIMIT).map do |job, schedule|
            { job: job.name, expression: schedule.expression, next_at: Reads.iso(schedule.next_after(time)&.to_i) }
          end
        end
      end
    end
  end
end
