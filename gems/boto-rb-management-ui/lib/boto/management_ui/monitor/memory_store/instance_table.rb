# frozen_string_literal: true

require "time"

module Boto
  module ManagementUi
    module Monitor
      class MemoryStore
        # Instances by service and name, with the last batch seen from each one.
        class InstanceTable
          def initialize
            @instances = {}
          end

          def record(service, batch, received_at)
            instances = (@instances[service] ||= {})
            instances[batch["instance"]] = {
              "last_seen" => received_at, "started_at" => Time.iso8601(batch["started_at"]),
              "process" => batch["process"],
              "in_flight" => batch["in_flight"], "runtime" => batch["runtime"],
              "streams_open" => batch.dig("streams", "open")
            }
          end

          def services
            @instances.keys
          end

          def list(service)
            @instances.fetch(service, {}).map { |name, info| info.merge("instance" => name) }
          end

          def runtime(service)
            @instances.fetch(service, {}).transform_values { |info| info["runtime"] }
          end

          def prune(cutoff)
            @instances.each_value { |instances| instances.delete_if { |_name, info| info["last_seen"] < cutoff } }
            @instances.delete_if { |_service, instances| instances.empty? }
          end
        end
      end
    end
  end
end
