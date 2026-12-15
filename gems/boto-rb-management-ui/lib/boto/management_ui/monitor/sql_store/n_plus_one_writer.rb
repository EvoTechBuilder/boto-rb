# frozen_string_literal: true

require "time"

module Boto
  module ManagementUi
    module Monitor
      class SqlStore
        # One row per fingerprint: counts add up, the biggest max_repeats wins and first_at stays, as in MemoryStore.
        class NPlusOneWriter
          TABLE = :boto_monitor_n_plus_ones

          def initialize(reader, statements)
            @reader = reader
            @statements = statements
          end

          def write(service, n_plus_ones)
            n_plus_ones.each { |entry| remember(service, entry) }
          end

          private

          # Same race as the ErrorWriter: another gateway worker may insert the fingerprint first, so the count goes
          # into the row that worker created.
          def remember(service, entry)
            key = { service: service, fingerprint: entry["fingerprint"] }
            previous = stored(key)
            return add(key, previous, entry) if previous
            return if @statements.insert_new(TABLE, row(entry).merge(key))

            add(key, stored(key), entry)
          end

          def stored(key)
            @reader.locked_first(@reader.query(TABLE).where(**key))
          end

          def add(key, previous, entry)
            @statements.update(TABLE, key, row(entry).merge(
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
