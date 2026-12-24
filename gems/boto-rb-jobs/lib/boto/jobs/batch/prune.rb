# frozen_string_literal: true

module Boto
  module Jobs
    module Batch
      # Deletes completed instances older than a cutoff, with their steps, a batch of rows at a time. A failed or
      # running instance is never matched: its steps are the resume point.
      class Prune
        LIMIT = 500

        def initialize(pool, clock: DatabaseClock.new(pool))
          @pool = pool
          @clock = clock
        end

        # Returns how many instances were deleted.
        def call(older_than:, limit: LIMIT)
          removed = 0
          loop do
            ids = expired(older_than, limit)
            return removed if ids.empty?

            removed += delete(ids)
          end
        end

        private

        def expired(older_than, limit)
          @pool.select_column(
            "SELECT id FROM boto_job_instances WHERE status = 'completed' " \
            "AND finished_at < #{@clock.sql} - #{Queue::Sql.mark(@pool, 1)} " \
            "ORDER BY id LIMIT #{Queue::Sql.mark(@pool, 2)}",
            [older_than, limit]
          )
        end

        # The steps go first, while their instance is still completed; the instances are then deleted in the same
        # transaction, and the count is the one of the second statement.
        def delete(ids)
          @pool.transaction do
            @pool.execute("DELETE FROM boto_job_steps WHERE instance_id IN (SELECT id FROM boto_job_instances " \
                          "WHERE status = 'completed' AND id IN (#{marks(ids)}))", ids)
            @pool.execute("DELETE FROM boto_job_instances WHERE status = 'completed' AND id IN (#{marks(ids)})", ids)
          end
        end

        def marks(ids) = Queue::Sql.marks(@pool, 1, ids.size)
      end
    end
  end
end
