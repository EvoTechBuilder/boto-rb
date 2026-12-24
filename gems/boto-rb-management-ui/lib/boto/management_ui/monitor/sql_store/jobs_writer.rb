# frozen_string_literal: true

require "json"

module Boto
  module ManagementUi
    module Monitor
      class SqlStore
        # Writes the jobs of a batch: the counters, the slots of the process, and the service row (when the last batch
        # with jobs came, its panel_actions flag and, when the batch brings one, the snapshot).
        class JobsWriter
          TABLE = :boto_monitor_jobs

          def initialize(reader, statements)
            @statements = statements
            @counts = JobCountsWriter.new(statements)
            @slots = JobSlotsWriter.new(reader, statements)
          end

          def write(batch, minute, received_at)
            jobs = batch["jobs"]
            @counts.write(batch["service"], minute, jobs["counts"])
            @slots.write(batch, received_at)
            write_service(batch["service"], jobs, received_at)
          end

          private

          def write_service(service, jobs, received_at)
            key = { service: service }
            values = { seen_at: received_at, panel_actions: jobs["panel_actions"] }
            @statements.update(TABLE, key, values) unless @statements.insert_new(TABLE, key.merge(values))
            write_snapshot(service, jobs["snapshot"]) if jobs["snapshot"]
          end

          # A snapshot with an "at" not newer than the stored one changes nothing.
          def write_snapshot(service, snapshot)
            at = Time.iso8601(snapshot["at"])
            values = { snapshot_at: at, snapshot: JSON.generate(snapshot.except("at")) }
            @statements.update_if_older(TABLE, { service: service }, values, column: :snapshot_at, time: at)
          end
        end
      end
    end
  end
end
