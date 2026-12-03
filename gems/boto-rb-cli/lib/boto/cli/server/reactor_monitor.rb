# frozen_string_literal: true

module Boto
  module CLI
    class Server
      # Runs as a fiber of the reactor: it sleeps a short interval and measures how late it wakes up. A late wake-up
      # means something held the reactor (synchronous code or a blocking driver), so every request of the process waits.
      class ReactorMonitor
        DEFAULT_INTERVAL = 0.05
        DEFAULT_THRESHOLD = 0.1
        MONOTONIC_CLOCK = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
        DEFAULT_SLEEPER = ->(seconds) { sleep(seconds) }
        MILLISECONDS = 1000
        MESSAGE = "[boto] the reactor was blocked for %d ms: " \
                  "synchronous code or a blocking driver holds every request of the process"

        def initialize(err:, interval: DEFAULT_INTERVAL, threshold: DEFAULT_THRESHOLD,
                       clock: MONOTONIC_CLOCK, sleeper: DEFAULT_SLEEPER)
          @err = err
          @interval = interval
          @threshold = threshold
          @clock = clock
          @sleeper = sleeper
          @stopped = false
        end

        # Blocks the calling fiber until #stop. Call it inside the reactor, or the sleep would hold it.
        def run
          until @stopped
            started_at = @clock.call
            @sleeper.call(@interval)
            check(started_at)
          end
        end

        # The run ends on the next tick.
        def stop
          @stopped = true
        end

        # Measures one tick that started at `started_at` and was meant to sleep `interval`.
        def check(started_at)
          lag = @clock.call - started_at - @interval
          return if lag <= @threshold

          @err.puts format(MESSAGE, lag_in_milliseconds(lag))
        end

        private

        def lag_in_milliseconds(lag) = (lag * MILLISECONDS).round
      end
    end
  end
end
