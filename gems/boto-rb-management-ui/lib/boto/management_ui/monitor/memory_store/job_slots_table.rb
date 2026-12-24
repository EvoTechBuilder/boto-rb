# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class MemoryStore
        # The slots of each process of a service, by instance and process id: a process's last batch replaces its
        # earlier one, and the reads sum the processes seen since a time.
        class JobSlotsTable
          def initialize
            @processes = {}
          end

          def add(batch, received_at)
            key = [batch["service"], batch["instance"], batch["process"]]
            @processes[key] = { "seen_at" => received_at, "queues" => batch["jobs"]["slots"] }
          end

          def rows(service, since)
            totals = Hash.new { |hash, queue| hash[queue] = { "slots" => 0, "busy" => 0 } }
            @processes.each do |(name, _instance, _process), process|
              next unless name == service && process["seen_at"] >= since

              process["queues"].each do |slot|
                totals[slot["queue"]]["slots"] += slot["slots"]
                totals[slot["queue"]]["busy"] += slot["busy"]
              end
            end
            totals.sort_by(&:first).map { |queue, sums| { "queue" => queue }.merge(sums) }
          end

          def prune(cutoff)
            @processes.delete_if { |_key, process| process["seen_at"] < cutoff }
          end
        end
      end
    end
  end
end
