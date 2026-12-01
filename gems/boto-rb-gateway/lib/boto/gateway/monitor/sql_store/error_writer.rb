# frozen_string_literal: true

require "json"
require "time"

module Boto
  module Gateway
    module Monitor
      class SqlStore
        # One row per fingerprint: the count adds up and first_at stays, as in MemoryStore.
        class ErrorWriter
          def initialize(database)
            @database = database
          end

          def write(service, errors)
            errors.each { |error| remember(service, error) }
          end

          private

          # Another gateway worker may insert the same fingerprint at the same time: the insert then does nothing
          # (Postgres answers nil), and the count goes into the row that worker created.
          def remember(service, error)
            dataset = @database[:boto_monitor_errors].where(service: service, fingerprint: error["fingerprint"])
            previous = dataset.for_update.first
            return add(dataset, previous, error) if previous
            return if @database[:boto_monitor_errors].insert_conflict.insert(error_row(error).merge(service: service))

            add(dataset, dataset.for_update.first, error)
          end

          def add(dataset, previous, error)
            dataset.update(error_row(error).merge(count: previous[:count] + error["count"], first_at: previous[:first_at]))
          end

          def error_row(error)
            {
              fingerprint: error["fingerprint"], class_name: error["class"], message: error["message"],
              location: error["location"], verb: error["verb"], route: error["route"], count: error["count"],
              first_at: Time.iso8601(error["first_at"]), last_at: Time.iso8601(error["last_at"]),
              backtrace: JSON.generate(error["backtrace"]), trace_id: error["trace_id"]
            }
          end
        end
      end
    end
  end
end
