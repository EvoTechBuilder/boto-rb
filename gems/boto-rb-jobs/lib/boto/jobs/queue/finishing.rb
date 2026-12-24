# frozen_string_literal: true

module Boto
  module Jobs
    class Queue
      # The end of a claimed job. Each write is guarded by the owner, so a worker that lost the job changes nothing:
      # the method returns false.
      module Finishing
        NO_ERROR = [nil, nil, nil].freeze

        # The end methods are named by the queue API; each returns whether the write held, so they are not `?` methods.
        # rubocop:disable Naming/PredicateMethod
        def complete(record) = mark_finished?(record, "completed", nil)

        def discard(record, error: nil) = mark_finished?(record, "discarded", error)

        def fail(record, error:) = mark_finished?(record, "failed", error)

        def retry_later(record, wait:, error:)
          update_if_owned?(record, <<~SQL, [wait.ceil, *error.binds])
            status = 'queued', owner = NULL, heartbeat_at = NULL, run_at = #{clock.sql} + #{Sql.mark(pool, 1)},
            error_class = #{Sql.mark(pool, 2)}, error_code = #{Sql.mark(pool, 3)}, error_location = #{Sql.mark(pool, 4)}
          SQL
        end

        # Back to the queue, ready now, and the attempt is given back: the process stopped, the job did not fail.
        def release(record)
          update_if_owned?(record, "status = 'queued', owner = NULL, heartbeat_at = NULL, run_at = #{clock.sql}, " \
                                   "attempts = attempts - 1", [])
        end
        # rubocop:enable Naming/PredicateMethod

        private

        def mark_finished?(record, status, error)
          update_if_owned?(record, "status = #{Sql.mark(pool, 1)}, finished_at = #{clock.sql}, " \
                                   "error_class = #{Sql.mark(pool, 2)}, error_code = #{Sql.mark(pool, 3)}, " \
                                   "error_location = #{Sql.mark(pool, 4)}", [status, *error_binds(error)])
        end

        def error_binds(error) = error ? error.binds : NO_ERROR

        # The assignments take placeholders 1..binds.size; the owner check comes after them.
        def update_if_owned?(record, assignments, binds)
          sql = "UPDATE boto_jobs SET #{assignments.strip} WHERE id = #{Sql.mark(pool, binds.size + 1)} " \
                "AND owner = #{Sql.mark(pool, binds.size + 2)} AND status = 'running'"
          pool.execute(sql, [*binds, record.id, record.owner]) == 1
        end
      end
    end
  end
end
