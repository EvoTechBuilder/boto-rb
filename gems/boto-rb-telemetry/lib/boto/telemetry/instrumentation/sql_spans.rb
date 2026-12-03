# frozen_string_literal: true

module Boto
  module Telemetry
    module Instrumentation
      # Adds an "sql" span to the trace of the running request for each statement, through the query hook of
      # boto-rb-data. One subscription serves every agent of the process; the last agent to stop drops it.
      module SqlSpans
        LOCK = Thread::Mutex.new
        KIND = "sql"

        @users = 0
        @subscription = nil

        class << self
          def retain
            return unless defined?(Boto::Database::QueryHook)

            LOCK.synchronize do
              @users += 1
              @subscription ||= Boto::Database::QueryHook.subscribe(method(:record))
            end
          end

          def release
            LOCK.synchronize do
              next if @users.zero?

              @users -= 1
              drop if @users.zero?
            end
          end

          # Runs on the query's fiber: the trace is the one of the request that issued the statement, and the count is
          # the request's. Both use the same normalized shape, so it is computed once.
          def record(sql, seconds)
            trace = Tracing::Current.trace
            counting = QueryCounter.running?
            return unless trace || counting

            shape = Sql.normalize(sql)
            QueryCounter.count(shape) if counting
            add_span(trace, shape, seconds) if trace
          end

          private

          def add_span(trace, shape, seconds)
            finished = Tracing::Current::CLOCK.call
            trace.add_span(KIND, shape, finished - seconds, finished)
          end

          def drop
            Boto::Database::QueryHook.unsubscribe(@subscription)
            @subscription = nil
          end
        end
      end
    end
  end
end
