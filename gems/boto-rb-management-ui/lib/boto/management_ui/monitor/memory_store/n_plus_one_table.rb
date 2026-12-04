# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class MemoryStore
        # N+1 groups by service, one per fingerprint: the count adds up, the biggest max_repeats wins, and first_at
        # stays.
        class NPlusOneTable
          include Staleness

          def initialize
            @groups = {}
          end

          def add(service, entries)
            known = (@groups[service] ||= {})
            entries.each do |entry|
              previous = known[entry["fingerprint"]]
              known[entry["fingerprint"]] = previous ? merge(previous, entry) : entry
            end
          end

          def get(service)
            @groups.fetch(service, {}).values
          end

          def prune(cutoff)
            @groups.each_value { |known| known.delete_if { |_fingerprint, entry| stale?(entry["last_at"], cutoff) } }
          end

          private

          def merge(previous, entry)
            entry.merge(
              "count" => previous["count"] + entry["count"],
              "max_repeats" => [previous["max_repeats"], entry["max_repeats"]].max, "first_at" => previous["first_at"]
            )
          end
        end
      end
    end
  end
end
