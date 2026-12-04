# frozen_string_literal: true

require "time"

module Boto
  module ManagementUi
    module Monitor
      class SqlStore
        # One row per fingerprint: counts add up, the biggest max_repeats wins and first_at stays, as in MemoryStore.
        class NPlusOneWriter
          def initialize(database)
            @database = database
          end

          def write(service, n_plus_ones)
            n_plus_ones.each { |entry| remember(service, entry) }
          end

          private

          # Same race as the ErrorWriter: another gateway worker may insert the fingerprint first, so the count goes
          # into the row that worker created.
          def remember(service, entry)
            dataset = @database[:boto_monitor_n_plus_ones].where(service: service, fingerprint: entry["fingerprint"])
            previous = dataset.for_update.first
            return add(dataset, previous, entry) if previous
            return if @database[:boto_monitor_n_plus_ones].insert_conflict.insert(row(entry).merge(service: service))

            add(dataset, dataset.for_update.first, entry)
          end

          def add(dataset, previous, entry)
            dataset.update(row(entry).merge(
              count: previous[:count] + entry["count"], max_repeats: [previous[:max_repeats], entry["max_repeats"]].max,
              first_at: previous[:first_at]
            ))
          end

          def row(entry)
            {
              fingerprint: entry["fingerprint"], verb: entry["verb"], route: entry["route"], sql: entry["sql"],
              count: entry["count"], max_repeats: entry["max_repeats"], first_at: Time.iso8601(entry["first_at"]),
              last_at: Time.iso8601(entry["last_at"]), trace_id: entry["trace_id"]
            }
          end
        end
      end
    end
  end
end
