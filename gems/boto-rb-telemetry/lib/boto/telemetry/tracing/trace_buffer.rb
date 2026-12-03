# frozen_string_literal: true

module Boto
  module Telemetry
    module Tracing
      # Holds the sampled traces of the current batch. Fibers push while the sender thread drains, so both take
      # the Mutex. Traces past the limit are counted, not kept, and take_dropped returns that count and zeroes it.
      class TraceBuffer
        DEFAULT_LIMIT = 100

        def initialize(limit: DEFAULT_LIMIT)
          @limit = limit
          @traces = []
          @dropped = 0
          @lock = Thread::Mutex.new
        end

        def push(trace)
          @lock.synchronize do
            if @traces.size < @limit
              @traces << trace
            else
              @dropped += 1
            end
          end
        end

        # Returns the traces kept since the last drain and starts the next batch empty.
        def drain
          @lock.synchronize do
            taken = @traces
            @traces = []
            taken
          end
        end

        def take_dropped
          @lock.synchronize do
            taken = @dropped
            @dropped = 0
            taken
          end
        end
      end
    end
  end
end
