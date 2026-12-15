# frozen_string_literal: true

module Boto
  module Orm
    class Pool
      # The idle connections and the count of opened ones. Opens lazily, up to size, and waits for a return.
      class Connections
        def initialize(target, size:, checkout_timeout:, time_zone: nil)
          @target = target
          @size = size
          @checkout_timeout = checkout_timeout
          @time_zone = time_zone
          @idle = Thread::Queue.new
          @mutex = Mutex.new
          @opened = 0
          @closed = false
        end

        def checkout
          raise Error, "pool is disconnected" if @closed

          adapter = acquire
          return adapter if adapter.alive?

          discard(adapter)
          checkout
        end

        def checkin(adapter)
          return discard(adapter) if @closed

          @idle.push(adapter)
        end

        def close
          @closed = true
          until (adapter = @idle.pop(timeout: 0)).nil?
            discard(adapter)
          end
        end

        def stats
          { size: @size, in_use: @opened - @idle.size, waiting: @idle.num_waiting }
        end

        private

        def acquire
          idle = @idle.pop(timeout: 0)
          return idle if idle
          return open_connection if reserve_slot

          @idle.pop(timeout: @checkout_timeout) || raise(PoolTimeout,
                                                         "no connection available within #{@checkout_timeout}s")
        end

        def reserve_slot
          @mutex.synchronize do
            return false if @opened >= @size

            @opened += 1
            true
          end
        end

        # The slot is reserved before the connect: fibers may run while it waits for the server.
        def open_connection
          @target.adapter_class.connect(time_zone: @time_zone, **@target.settings)
        rescue StandardError
          release_slot
          raise
        end

        def discard(adapter)
          adapter.close
        ensure
          release_slot
        end

        def release_slot
          @mutex.synchronize { @opened -= 1 }
        end
      end
    end
  end
end
