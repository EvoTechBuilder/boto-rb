# frozen_string_literal: true

require "json"
require "time"

module Boto
  module ManagementUi
    module Monitor
      class SqlStore
        # One row per fingerprint: the count adds up and first_at stays, as in MemoryStore.
        class ErrorWriter
          TABLE = :boto_monitor_errors

          def initialize(reader, statements)
            @reader = reader
            @statements = statements
          end

          def write(service, errors, source)
            errors.each { |error| remember(service, source, error) }
          end

          private

          # Another gateway worker may insert the same fingerprint at the same time: the insert then does nothing,
          # and the count goes into the row that worker created.
          def remember(service, source, error)
            key = { service: service, source: source, fingerprint: error["fingerprint"] }
            previous = stored(key)
            return add(key, previous, error) if previous
            return if @statements.insert_new(TABLE, error_row(error).merge(key))

            add(key, stored(key), error)
          end

          def stored(key)
            @reader.locked_first(@reader.query(TABLE).where(**key))
          end

          def add(key, previous, error)
            @statements.update(TABLE, key, error_row(error).merge(
                                             count: previous[:count] + error["count"], first_at: previous[:first_at],
                                             browsers: merge_browsers(previous[:browsers], error["browsers"])
                                           ))
          end

          def error_row(error)
            {
              fingerprint: error["fingerprint"], class_name: error["class"], message: error["message"],
              location: error["location"], verb: error["verb"], route: error["route"], count: error["count"],
              first_at: Time.iso8601(error["first_at"]), last_at: Time.iso8601(error["last_at"]),
              backtrace: JSON.generate(error["backtrace"]), trace_id: error["trace_id"],
              browsers: merge_browsers(nil, error["browsers"])
            }
          end

          # Server errors have no browsers (nil); browser errors add up the count of each browser.
          def merge_browsers(stored, incoming)
            return nil unless incoming

            totals = stored ? JSON.parse(stored) : {}
            JSON.generate(totals.merge(incoming) { |_browser, old, new| old + new })
          end
        end
      end
    end
  end
end
