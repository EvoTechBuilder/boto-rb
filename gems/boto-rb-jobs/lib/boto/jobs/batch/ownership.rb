# frozen_string_literal: true

module Boto
  module Jobs
    module Batch
      # The writes of a batch are guarded by the job's ownership. The check runs inside the caller's transaction, before
      # the write: the row lock (PostgreSQL) lasts until that transaction commits, so a recovery sweep cannot give the
      # job to another process in between.
      module Ownership
        module_function

        def guard(pool, record)
          pool.transaction do
            check!(pool, record)
            yield
          end
        end

        def check!(pool, record)
          held = pool.select_column(
            "SELECT id FROM boto_jobs WHERE id = #{Queue::Sql.mark(pool, 1)} AND owner = #{Queue::Sql.mark(pool, 2)} " \
            "AND status = 'running'#{Lock.suffix(pool)}", [record.id, record.owner]
          )
          raise OwnershipLost, "job #{record.id} is not running for this owner" if held.empty?
        end
      end
    end
  end
end
