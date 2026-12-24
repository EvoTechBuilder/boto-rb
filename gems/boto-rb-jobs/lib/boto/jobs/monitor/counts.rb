# frozen_string_literal: true

module Boto
  module Jobs
    class Monitor
      # The outcomes since the last drain, by job and queue. The fibers that run the jobs add to them and the telemetry
      # thread drains them, so each access is under a Mutex.
      class Counts
        STATUSES = %i[completed failed retried discarded].freeze
        MILLISECONDS = 1000

        def initialize
          @mutex = Mutex.new
          @rows = {}
        end

        def add(outcome)
          return unless STATUSES.include?(outcome.status)

          @mutex.synchronize do
            row = @rows[[outcome.record.job, outcome.record.queue]] ||= blank(outcome.record)
            row[outcome.status] += 1
            row[:duration_ms] += outcome.duration * MILLISECONDS
          end
        end

        def empty? = @mutex.synchronize { @rows.empty? }

        # The rows since the last drain; the next period starts empty.
        def drain
          @mutex.synchronize do
            rows = @rows.each_value.map { it.merge(duration_ms: it[:duration_ms].round(1)) }
            @rows = {}
            rows
          end
        end

        private

        def blank(record)
          { job: record.job, queue: record.queue, completed: 0, failed: 0, retried: 0, discarded: 0, duration_ms: 0.0 }
        end
      end
    end
  end
end
