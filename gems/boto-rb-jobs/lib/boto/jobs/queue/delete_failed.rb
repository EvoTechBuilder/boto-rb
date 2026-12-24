# frozen_string_literal: true

module Boto
  module Jobs
    class Queue
      # Deletes a failed job, one statement: the status, the batch link and the batch classes are checked by the same
      # DELETE, so no other process can change the job in between. A batch (its instance or its class) never goes.
      class DeleteFailed
        def initialize(pool)
          @pool = pool
        end

        def call(id, batch_jobs:)
          @pool.execute(
            "DELETE FROM boto_jobs WHERE id = #{Sql.mark(@pool, 1)} AND status = 'failed' AND instance_id IS NULL" \
            "#{not_batch_clause(batch_jobs)}", [id, *batch_jobs]
          ) == 1
        end

        private

        def not_batch_clause(batch_jobs)
          return "" if batch_jobs.empty?

          " AND job NOT IN (#{Sql.marks(@pool, 2, batch_jobs.size)})"
        end
      end
    end
  end
end
