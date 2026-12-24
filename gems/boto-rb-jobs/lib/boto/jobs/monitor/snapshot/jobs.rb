# frozen_string_literal: true

module Boto
  module Jobs
    class Monitor
      class Snapshot
        # The running, scheduled and failed jobs: each a total and the first items of its list, from the statements
        # in the migrations' indexes. The limit is the last placeholder of each list.
        class Jobs
          RUNNING_COLUMNS = %i[id job queue params owner started_at attempts].freeze
          SCHEDULED_COLUMNS = %i[id job queue params run_at attempts].freeze
          FAILED_COLUMNS = %i[id job queue params attempts finished_at error_class error_code error_location].freeze
          RUNNING = "FROM boto_jobs WHERE status = 'running'"
          FAILED = "FROM boto_jobs WHERE status = 'failed'"

          def initialize(pool:, params:, batch_names:, limit:)
            @pool = pool
            @params = params
            @batch_names = batch_names
            @limit = limit
          end

          def running
            listing(RUNNING, [], RUNNING_COLUMNS, "ORDER BY started_at, id") { running_item(it) }
          end

          def scheduled(now)
            where = "FROM boto_jobs WHERE status = 'queued' AND run_at > #{Queue::Sql.mark(@pool, 1)}"
            listing(where, [now], SCHEDULED_COLUMNS, "ORDER BY run_at, id") { scheduled_item(it) }
          end

          def failed
            listing(FAILED, [], FAILED_COLUMNS, "ORDER BY finished_at DESC, id DESC") { failed_item(it) }
          end

          private

          def listing(where, binds, columns, order)
            total = Reads.count(@pool, where, binds)
            rows = Reads.rows(@pool, columns, "#{where} #{order} LIMIT #{Queue::Sql.mark(@pool, binds.size + 1)}",
                              [*binds, @limit])
            { total:, items: rows.map { yield it } }
          end

          def running_item(row)
            { id: row[:id], job: row[:job], queue: row[:queue], params: @params.call(row[:params]),
              process: Queue::Owner.process(row[:owner]), started_at: Reads.iso(row[:started_at]),
              attempt: row[:attempts] }
          end

          def scheduled_item(row)
            { id: row[:id], job: row[:job], queue: row[:queue], params: @params.call(row[:params]),
              run_at: Reads.iso(row[:run_at]), attempt: row[:attempts] + 1,
              kind: row[:attempts].zero? ? "wait" : "retry" }
          end

          def failed_item(row)
            { id: row[:id], job: row[:job], queue: row[:queue], params: @params.call(row[:params]),
              attempts: row[:attempts], finished_at: Reads.iso(row[:finished_at]), error_class: row[:error_class],
              error_code: row[:error_code], error_location: row[:error_location],
              batch: @batch_names.include?(row[:job]) }
          end
        end
      end
    end
  end
end
