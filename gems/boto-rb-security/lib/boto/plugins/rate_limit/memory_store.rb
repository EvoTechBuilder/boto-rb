# frozen_string_literal: true

module Boto
  module Plugins
    class RateLimit < Boto::Plugin
      # In-process fixed-window counter. Each period keeps only its current window: when the window
      # of a period changes, the old one is dropped and the other periods are left alone. max_keys
      # caps the live keys of the whole store (oldest evicted first, from the current window).
      # Evicted keys restart at zero, so a client with many IPs can reset an old key's count.
      # Counts are lost on restart and are not shared between processes.
      class MemoryStore
        MIN_RESET_SECONDS = 1
        DEFAULT_MAX_KEYS = 100_000

        # index: the window number; counts: key => requests in that window.
        Window = Struct.new(:index, :counts)

        def initialize(clock:, max_keys: DEFAULT_MAX_KEYS)
          @clock = clock
          @max_keys = positive_integer!(max_keys)
          @mutex = Mutex.new
          @windows = {}
          @size = 0
        end

        # Returns [count, reset_in]: the requests counted for key in the current window of period,
        # and the whole seconds left until that window ends.
        def increment(key, period)
          now = @clock.call
          index = (now / period).floor
          @mutex.synchronize do
            window = current_window(period, index)
            count = count_request(window, key)
            [count, reset_in(now, index, period)]
          end
        end

        # Number of live counters (one per key in each period's current window).
        def size
          @mutex.synchronize { @size }
        end

        private

        def positive_integer!(value)
          return value if value.is_a?(Integer) && value.positive?

          raise ArgumentError, "max_keys must be a positive Integer, got #{value.inspect}"
        end

        # Allocates a window only when the period moves to a new one, so the common path allocates nothing.
        def current_window(period, index)
          window = @windows[period]
          return window if window && window.index == index

          @size -= window.counts.size if window
          @windows[period] = Window.new(index, {})
        end

        # Hash keeps insertion order, so shift removes the oldest key in O(1).
        def count_request(window, key)
          counts = window.counts
          if counts.key?(key)
            counts[key] += 1
          else
            evict_oldest(window) if @size >= @max_keys
            @size += 1
            counts[key] = 1
          end
        end

        # The current window gives up its oldest key; if it is empty, the first window that has keys does.
        def evict_oldest(window)
          holder = window.counts.empty? ? @windows.each_value.find { |other| !other.counts.empty? } : window
          holder.counts.shift
          @size -= 1
        end

        def reset_in(now, index, period)
          window_end = (index + 1) * period
          [(window_end - now).ceil, MIN_RESET_SECONDS].max
        end
      end
    end
  end
end
