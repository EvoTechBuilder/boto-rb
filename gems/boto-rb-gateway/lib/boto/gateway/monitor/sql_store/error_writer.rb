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

          def remember(service, error)
            dataset = @database[:boto_monitor_errors].where(service: service, fingerprint: error["fingerprint"])
            previous = dataset.first
            if previous
              values = error_row(error).merge(count: previous[:count] + error["count"], first_at: previous[:first_at])
              dataset.update(values)
            else
              @database[:boto_monitor_errors].insert(error_row(error).merge(service: service))
            end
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
