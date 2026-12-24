# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class SqlStore
        # Adds the job counters of a batch to their minute rows. The sums happen in the database, in one UPDATE; a key
        # without a row yet is inserted. Two workers may insert the same key at once, and the reads sum the rows.
        class JobCountsWriter
          TABLE = :boto_monitor_job_counts
          COUNTERS = %i[completed failed retried discarded duration_ms].freeze

          def initialize(statements)
            @statements = statements
          end

          def write(service, minute, counts)
            counts.each { |entry| add(service, minute, entry) }
          end

          private

          def add(service, minute, entry)
            key = { service: service, minute: minute, job: entry["job"], queue: entry["queue"] }
            values = COUNTERS.to_h { |counter| [counter, entry[counter.to_s]] }
            return if @statements.update(TABLE, key, values, summed: COUNTERS).positive?

            @statements.insert(TABLE, key.merge(values))
          end
        end
      end
    end
  end
end
