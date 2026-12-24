# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class SqlStore
        # The reads of the panel's requests: the live open ones of a service and the newest request of each job.
        class JobActionReader
          TABLE = :boto_monitor_job_actions

          def initialize(reader)
            @reader = reader
          end

          def open_count(service, now)
            query = @reader.query(TABLE)
            query.where(service: service, open_slot: JobActionWriter::OPEN_SLOT)
                 .where(query[:created_at] >= JobActions.cutoff(now)).count
          end

          def latest(service, job_ids, now)
            return {} if job_ids.empty?

            query = @reader.query(TABLE)
            rows = @reader.all(query.where(service: service).where(query[:job_id].in(job_ids)).order(:id))
            rows.to_h { |row| [row[:job_id], visible(row, now)] }
          end

          private

          def visible(row, now)
            status = JobActions.status_at(status: row[:status], created_at: row[:created_at], now: now)
            Rows.job_action(row).merge("status" => status)
          end
        end
      end
    end
  end
end
