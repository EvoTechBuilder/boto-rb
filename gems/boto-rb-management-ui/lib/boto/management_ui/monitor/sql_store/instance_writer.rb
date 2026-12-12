# frozen_string_literal: true

require "time"

module Boto
  module ManagementUi
    module Monitor
      class SqlStore
        # Keeps one row per process of an instance, and one runtime row per instance and minute (the last batch wins).
        class InstanceWriter
          INSTANCES = :boto_monitor_instances
          RUNTIME = :boto_monitor_runtime
          SUMMED = BatchSchema::SUMMED_RUNTIME.map(&:to_sym).freeze

          def initialize(statements)
            @statements = statements
          end

          def write(batch, minute, received_at)
            process_key = { service: batch["service"], instance: batch["instance"], process: batch["process"] }
            upsert(INSTANCES, process_key, instance_values(batch, received_at),
                   started_at: Time.iso8601(batch["started_at"]))
            upsert_runtime(process_key.merge(minute: minute), runtime_values(batch))
          end

          private

          # Updates the row when it exists, so on_insert (started_at) is only set once.
          def upsert(table, key, values, on_insert = {})
            return if @statements.update(table, key, values).positive?

            @statements.insert(table, key.merge(on_insert, values))
          end

          def upsert_runtime(key, values)
            return if @statements.update(RUNTIME, key, accumulate(values), summed: SUMMED).positive?

            @statements.insert(RUNTIME, key.merge(values))
          end

          # A NULL summed value adds nothing, so its column is left out of the update.
          def accumulate(values)
            values.reject { |column, value| SUMMED.include?(column) && value.nil? }
          end

          def instance_values(batch, received_at)
            { boto_version: batch["boto"], last_seen_at: received_at, in_flight: batch["in_flight"],
              streams_open: batch.dig("streams", "open") }
          end

          def runtime_values(batch)
            runtime = batch["runtime"]
            pool = runtime["pool"] || {}
            Rows::RUNTIME_COLUMNS.to_h { |column| [column.to_sym, runtime[column]] }.merge(
              pool_size: pool["size"], pool_in_use: pool["in_use"], in_flight: batch["in_flight"]
            )
          end
        end
      end
    end
  end
end
