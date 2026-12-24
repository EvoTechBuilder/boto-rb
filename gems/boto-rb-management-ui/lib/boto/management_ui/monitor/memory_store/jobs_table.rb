# frozen_string_literal: true

require "time"

module Boto
  module ManagementUi
    module Monitor
      class MemoryStore
        # Per service: when the last batch with jobs came, its panel_actions flag, and the newest snapshot. A
        # snapshot older than the stored one does not replace it, and a batch without one keeps the stored one.
        class JobsTable
          def initialize
            @services = {}
          end

          def add(service, jobs, received_at)
            entry = @services.fetch(service, {})
            @services[service] = entry.merge("seen_at" => received_at, "panel_actions" => jobs["panel_actions"],
                                             "snapshot" => newer(entry["snapshot"], timed(jobs["snapshot"])))
          end

          def include?(service)
            @services.key?(service)
          end

          def panel_actions(service)
            @services.dig(service, "panel_actions") || false
          end

          def snapshot(service)
            @services.dig(service, "snapshot")
          end

          def prune(cutoff)
            @services.delete_if { |_service, entry| entry["seen_at"] < cutoff }
          end

          private

          def timed(snapshot)
            snapshot&.merge("at" => Time.iso8601(snapshot["at"]))
          end

          def newer(current, incoming)
            return current if incoming.nil?
            return incoming if current.nil? || incoming["at"] > current["at"]

            current
          end
        end
      end
    end
  end
end
