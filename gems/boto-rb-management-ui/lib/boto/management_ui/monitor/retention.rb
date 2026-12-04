# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      # Purges what is past the retention windows, every hour, from a thread. Only stores with #purge are purged;
      # MemoryStore keeps its own window.
      class Retention
        SECONDS_PER_DAY = 86_400
        DEFAULT_INTERVAL = 3600
        DEFAULT_METRICS_DAYS = 7
        DEFAULT_TRACES_DAYS = 3

        def initialize(store:, metrics_days: DEFAULT_METRICS_DAYS, traces_days: DEFAULT_TRACES_DAYS,
                       clock: Time, interval: DEFAULT_INTERVAL, log: $stderr)
          @store = store
          @metrics_window = metrics_days * SECONDS_PER_DAY
          @traces_window = traces_days * SECONDS_PER_DAY
          @clock = clock
          @interval = interval
          @log = log
          @wakeup = Thread::Queue.new
        end

        def run_once
          return unless @store.respond_to?(:purge)

          now = @clock.now
          @store.purge(before_metrics: now - @metrics_window, before_traces: now - @traces_window)
        end

        def start
          @thread = Thread.new { loop_until_stopped }
          self
        end

        # Pushing wakes the thread at once, so stop does not wait for the interval.
        def stop
          return unless @thread

          @wakeup.push(:stop)
          @thread.join
          @thread = nil
        end

        private

        def loop_until_stopped
          until @wakeup.pop(timeout: @interval)
            run_once_logging
          end
        end

        def run_once_logging
          run_once
        rescue StandardError => error
          @log.puts("boto monitor retention failed: #{error.class}: #{error.message}")
        end
      end
    end
  end
end
