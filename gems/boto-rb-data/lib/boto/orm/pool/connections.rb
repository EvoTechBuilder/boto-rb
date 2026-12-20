# frozen_string_literal: true

module Boto
  module Orm
    class Pool
      # The idle connections and the count of opened ones. Opens lazily, up to size, and waits for a return.
      # Fair: a checkout that finds someone waiting queues behind them, and a return goes straight to the oldest waiter.
      class Connections
        # Handed to a waiter when a slot is free: it opens the connection itself, so the slot is not counted twice.
        OPEN_SLOT = Object.new.freeze

        def initialize(target, size:, checkout_timeout:, time_zone: nil, prepared_statements: true)
          @target = target
          @size = size
          @checkout_timeout = checkout_timeout
          @time_zone = time_zone
          @prepared_statements = prepared_statements
          @idle = []
          @waiters = Waiters.new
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
          discard(adapter) unless reusable?(adapter) && @mutex.synchronize { keep?(adapter) }
        end

        def close
          idle = @mutex.synchronize do
            @closed = true
            @idle.shift(@idle.size)
          end
          idle.each { discard(it) }
        end

        def stats
          @mutex.synchronize { { size: @size, in_use: @opened - @idle.size, waiting: @waiters.size } }
        end

        private

        # A connection left inside a transaction is closed, not handed to the next checkout with the open work.
        def reusable?(adapter)
          adapter.alive? && adapter.idle_transaction?
        end

        # Under the mutex. A closed pool keeps nothing; otherwise the oldest waiter gets it before the idle list.
        def keep?(adapter)
          return false if @closed

          @idle.push(adapter) unless @waiters.hand_off?(adapter)
          true
        end

        def acquire
          value = @mutex.synchronize { take_or_queue }
          value = await(value) if value.is_a?(Thread::Queue)
          value.equal?(OPEN_SLOT) ? open_connection : value
        end

        # Under the mutex. Idle connections exist only with no waiter, so a newcomer may skip the line only then.
        def take_or_queue
          adapter = @idle.pop
          return adapter if adapter
          return OPEN_SLOT if @waiters.empty? && reserve_slot?

          @waiters.enter
        end

        def reserve_slot?
          return false if @opened >= @size

          @opened += 1
          true
        end

        def await(ticket)
          ticket.pop(timeout: @checkout_timeout) || withdraw(ticket)
        end

        # A value handed over at the same instant as the timeout is used, not lost.
        def withdraw(ticket)
          @mutex.synchronize do
            handed = ticket.pop(timeout: 0)
            return handed if handed

            @waiters.leave(ticket)
          end
          raise PoolTimeout, "no connection available within #{@checkout_timeout}s"
        end

        # The slot is reserved before the connect: fibers may run while it waits for the server.
        def open_connection
          @target.adapter_class.connect(time_zone: @time_zone, prepared_statements: @prepared_statements,
                                        **@target.settings)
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
          @mutex.synchronize { free_slot }
        end

        # Under the mutex. The slot passes to the oldest waiter, which opens the connection; with none, it is freed.
        def free_slot
          return if !@closed && @waiters.hand_off?(OPEN_SLOT)

          @opened -= 1
        end
      end
    end
  end
end
