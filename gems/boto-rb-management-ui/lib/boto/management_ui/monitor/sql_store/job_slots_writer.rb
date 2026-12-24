# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class SqlStore
        # Keeps the slots of a process: its last batch replaces the rows it wrote before, one row per queue.
        class JobSlotsWriter
          TABLE = :boto_monitor_job_slots

          def initialize(reader, statements)
            @reader = reader
            @statements = statements
          end

          def write(batch, received_at)
            process = { service: batch["service"], instance: batch["instance"], process: batch["process"] }
            @reader.query(TABLE).where(**process).delete
            batch["jobs"]["slots"].each { |slot| insert(process, slot, received_at) }
          end

          private

          def insert(process, slot, received_at)
            @statements.insert(TABLE, process.merge(queue: slot["queue"], slots: slot["slots"], busy: slot["busy"],
                                                    last_seen_at: received_at))
          end
        end
      end
    end
  end
end
