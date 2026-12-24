# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class MemoryStore
        # Job counters by service, minute, job and queue. A batch adds into the row of its key, so the batches,
        # replicas and processes of a service sum up, as the SQL store does.
        class JobCountsTable
          COUNTERS = %w[completed failed retried discarded duration_ms].freeze
          EMPTY = { "completed" => 0, "failed" => 0, "retried" => 0, "discarded" => 0, "duration_ms" => 0.0 }.freeze

          def initialize
            @rows = {}
          end

          def add(service, minute, counts)
            counts.each do |entry|
              key = [service, minute, entry["job"], entry["queue"]]
              @rows[key] = sum(@rows.fetch(key) { EMPTY }, entry)
            end
          end

          def rows(service:, from:, to:)
            found = @rows.select { |(name, minute, _job, _queue), _row| name == service && in_range?(minute, from, to) }
            found.map { |(_name, minute, job, queue), row| row_of(minute, job, queue, row) }
                 .sort_by { |row| [row["minute"], row["job"], row["queue"]] }
          end

          def prune(cutoff)
            @rows.delete_if { |(_name, minute, _job, _queue), _row| minute < cutoff.to_i }
          end

          private

          def in_range?(minute, from, to)
            minute >= from.to_i && minute < to.to_i
          end

          def row_of(minute, job, queue, counters)
            { "minute" => Time.at(minute).utc, "job" => job, "queue" => queue }.merge(counters)
          end

          def sum(previous, entry)
            COUNTERS.to_h { |counter| [counter, previous[counter] + entry[counter]] }
          end
        end
      end
    end
  end
end
