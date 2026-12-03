# frozen_string_literal: true

module Boto
  module Redis
    class PubSubStore
      # Delays between reconnection attempts: they start at INITIAL_DELAY and double up to MAX_DELAY.
      class Backoff
        INITIAL_DELAY = 0.1
        MAX_DELAY = 5
        FACTOR = 2

        def initialize(initial: INITIAL_DELAY, max: MAX_DELAY, factor: FACTOR)
          raise ArgumentError, "backoff delays must be positive" unless initial.positive? && max.positive?

          @initial = initial
          @max = max
          @factor = factor
          reset
        end

        def next_delay
          delay = @next
          @next = [@next * @factor, @max].min
          delay
        end

        def reset = @next = [@initial, @max].min
      end
    end
  end
end
