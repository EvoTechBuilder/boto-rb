# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class SqlStore
        # The writes of the panel's requests: a new one (or the open one already there), the take of the agent and the
        # results it reports. Each take is one UPDATE per row, guarded by the status: two takes never get one row.
        class JobActionWriter
          TABLE = :boto_monitor_job_actions
          OPEN_SLOT = 1

          def initialize(reader, statements)
            @reader = reader
            @statements = statements
          end

          # Closes the expired open request of the job, then inserts the new one: the unique index lets only one win.
          def request(service, job_id, action, user, now)
            close_expired(service, job_id, now)
            @statements.insert_new(TABLE, new_row(service, job_id, action, user, now))
            Rows.job_action(open_row(service, job_id))
          end

          def take(service, now)
            cutoff = JobActions.cutoff(now)
            candidates(service, cutoff).filter_map do |row|
              Rows.job_action(row).merge("status" => JobActions::SENT) if claimed?(service, row[:id], now, cutoff)
            end
          end

          def complete(service, results, now)
            results.each do |result|
              key = { service: service, id: result["id"], status: JobActions::SENT }
              @statements.update(TABLE, key, { status: result["status"], finished_at: now, open_slot: nil })
            end
          end

          private

          def close_expired(service, job_id, now)
            key = { service: service, job_id: job_id, open_slot: OPEN_SLOT }
            @statements.update_if_older(TABLE, key, { open_slot: nil }, column: :created_at,
                                                                        time: JobActions.cutoff(now))
          end

          def new_row(service, job_id, action, user, now)
            { service: service, job_id: job_id, action: action, requested_by: user, status: JobActions::PENDING,
              open_slot: OPEN_SLOT, created_at: now }
          end

          def open_row(service, job_id)
            @reader.first(@reader.query(TABLE).where(service: service, job_id: job_id, open_slot: OPEN_SLOT))
          end

          def candidates(service, cutoff)
            query = @reader.query(TABLE)
            @reader.all(query.where(service: service, status: JobActions::PENDING)
                             .where(query[:created_at] >= cutoff).order(:id).limit(JobActions::MAX_TAKE))
          end

          def claimed?(service, id, now, cutoff)
            key = { service: service, id: id, status: JobActions::PENDING }
            @statements.update_if_recent(TABLE, key, { status: JobActions::SENT, sent_at: now },
                                         column: :created_at, time: cutoff).positive?
          end
        end
      end
    end
  end
end
