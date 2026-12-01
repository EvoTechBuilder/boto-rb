# frozen_string_literal: true

require "time"

module Boto
  module Gateway
    module Monitor
      class SqlStore
        # Keeps one row per process of an instance, and one runtime row per instance and minute (the last batch wins).
        class InstanceWriter
          def initialize(database)
            @database = database
          end

          def write(batch, minute, received_at)
            service = batch["service"]
            process_key = { service: service, instance: batch["instance"], process: batch["process"] }
            upsert(:boto_monitor_instances, process_key, instance_values(batch, received_at),
                   started_at: Time.iso8601(batch["started_at"]))
            upsert(:boto_monitor_runtime, process_key.merge(minute: minute), runtime_values(batch))
          end

          private

          # Updates the row when it exists, so on_insert (started_at) is only set once.
          def upsert(table, key, values, on_insert = {})
            dataset = @database[table].where(key)
            dataset.insert(key.merge(on_insert, values)) if dataset.update(values).zero?
          end

          def instance_values(batch, received_at)
            { boto_version: batch["boto"], last_seen_at: received_at, in_flight: batch["in_flight"] }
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
