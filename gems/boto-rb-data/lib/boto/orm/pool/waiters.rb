# frozen_string_literal: true

module Boto
  module Orm
    class Pool
      # The FIFO of checkouts waiting for a connection. Each waiter gets its own Thread::Queue, built under contention
      # only. Not thread-safe on its own: the pool calls it while holding its mutex.
      class Waiters
        def initialize
          @line = []
        end

        def empty?
          @line.empty?
        end

        def size
          @line.size
        end

        def enter
          ticket = Thread::Queue.new
          @line.push(ticket)
          ticket
        end

        # Gives the value to the longest waiter. Returns false when nobody waits, so the caller keeps the value.
        def hand_off?(value)
          ticket = @line.shift
          return false unless ticket

          ticket.push(value)
          true
        end

        def leave(ticket)
          @line.delete(ticket)
        end
      end
    end
  end
end
