# frozen_string_literal: true

module Boto
  module Telemetry
    module Browser
      # In-process fixed-window limit for the RUM endpoint, used when the project has no :rate_limit. Same contract as
      # the store of :rate_limit (check! raises TooManyRequests past the limit). Keeps counters for one window only and
      # at most max_keys keys, evicting the oldest, so a flood of addresses cannot grow the memory.
      class RateWindow
        DEFAULT_LIMIT = 60
        DEFAULT_PERIOD = 60
        DEFAULT_MAX_KEYS = 10_000
        MIN_RESET_SECONDS = 1
        MONOTONIC = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }

        def initialize(limit: DEFAULT_LIMIT, period: DEFAULT_PERIOD, max_keys: DEFAULT_MAX_KEYS, clock: MONOTONIC)
          @limit = limit
          @period = period
          @max_keys = max_keys
          @clock = clock
          @window = nil
          @counts = {}
          @mutex = Thread::Mutex.new
        end

        def check!(key)
          count, reset_in = increment(key)
          raise Boto::Error::TooManyRequests.new(reset_in) if count > @limit

          nil
        end

        private

        # Returns [count, reset_in] for the key in the current window.
        def increment(key)
          now = @clock.call
          window = (now / @period).floor
          @mutex.synchronize do
            @counts = {} unless window == @window
            @window = window
            [count_request(key), reset_in(now, window)]
          end
        end

        # Hash keeps insertion order, so shift drops the oldest key in O(1).
        def count_request(key)
          if @counts.key?(key)
            @counts[key] += 1
          else
            @counts.shift if @counts.size >= @max_keys
            @counts[key] = 1
          end
        end

        def reset_in(now, window)
          window_end = (window + 1) * @period
          [(window_end - now).ceil, MIN_RESET_SECONDS].max
        end
      end
    end
  end
end
