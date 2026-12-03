# frozen_string_literal: true

require "time"

module Boto
  module Telemetry
    module Instrumentation
      # Groups the requests that repeated a statement, by route and statement shape. A group counts the requests that
      # had the repetition, keeps the most repeats seen in one request and the trace of the last one.
      class NPlusOnes
        DEFAULT_THRESHOLD = 5
        DEFAULT_LIMIT = 50

        attr_reader :dropped

        def initialize(clock:, limit: DEFAULT_LIMIT)
          @clock = clock
          @limit = limit
          @groups = {}
          @dropped = 0
          # Requests record from the reactor while the sender thread drains, as in Errors.
          @lock = Thread::Mutex.new
        end

        def record(verb:, route:, sql:, repeats:, trace_id:)
          key = "#{verb} #{route}|#{sql}"
          now = timestamp
          @lock.synchronize { add(key, verb:, route:, sql:, repeats:, trace_id:, now:) }
        end

        # Returns the groups in batch format and starts the next batch empty.
        def drain
          @lock.synchronize do
            groups = @groups.values
            @groups = {}
            @dropped = 0
            groups
          end
        end

        private

        def add(key, verb:, route:, sql:, repeats:, trace_id:, now:)
          group = @groups[key] || open_group(key, verb:, route:, sql:, now:)
          return @dropped += 1 if group.nil?

          group[:count] += 1
          group[:max_repeats] = repeats if repeats > group[:max_repeats]
          group[:last_at] = now
          group[:trace_id] = trace_id
        end

        def open_group(key, verb:, route:, sql:, now:)
          return nil if @groups.size >= @limit

          @groups[key] = {
            fingerprint: key, verb:, route:, sql:, count: 0, max_repeats: 0, first_at: now, last_at: now, trace_id: nil
          }
        end

        def timestamp
          @clock.call.getutc.iso8601
        end
      end
    end
  end
end
