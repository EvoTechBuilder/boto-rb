# frozen_string_literal: true

module Boto
  class Stream
    # The open SSE streams of an App and the limits on them. #reserve returns a Ticket, or a Symbol refusal
    # (:draining, :max_connections, :max_per_client); callers tell them apart with `ticket.is_a?(Symbol)`.
    class Registry
      REFUSED_DRAINING = :draining
      REFUSED_MAX_CONNECTIONS = :max_connections
      REFUSED_MAX_PER_CLIENT = :max_per_client
      SHUTDOWN_REASON = :shutdown

      Ticket = Data.define(:route, :client_key)
      # Mutable state lives here, not on the ticket: the fiber and closer are set by #attach.
      Slot = Struct.new(:fiber, :closer)

      def initialize(max_connections:, max_per_client:)
        @max_connections = max_connections
        @max_per_client = max_per_client
        @slots = {}.compare_by_identity
        @per_client = Hash.new(0)
        @draining = false
        @lock = Mutex.new
      end

      def reserve(route, client_key)
        @lock.synchronize { admit(route, client_key) }
      end

      # A stream reserved before a drain but attached after it missed the drain's closers, so it closes now.
      def attach(ticket, fiber, closer)
        late = @lock.synchronize { fill(@slots[ticket], fiber, closer) && @draining }
        close(closer) if late
        nil
      end

      # Idempotent: a ticket already released (or never reserved) frees nothing.
      def release(ticket)
        @lock.synchronize { free(ticket) }
        nil
      end

      # Closers run outside the lock, so one that calls back into the registry does not deadlock.
      def drain!
        closers = @lock.synchronize { start_draining }
        closers.each { |closer| close(closer) }
        nil
      end

      def count = @lock.synchronize { @slots.size }

      def draining? = @lock.synchronize { @draining }

      def fibers = @lock.synchronize { @slots.each_value.filter_map(&:fiber) }

      private

      def admit(route, client_key)
        refusal = refusal_for(client_key)
        return refusal if refusal

        ticket = Ticket.new(route:, client_key:)
        @slots[ticket] = Slot.new
        @per_client[client_key] += 1
        ticket
      end

      def refusal_for(client_key)
        return REFUSED_DRAINING if @draining
        return REFUSED_MAX_CONNECTIONS if @slots.size >= @max_connections
        return REFUSED_MAX_PER_CLIENT if @per_client[client_key] >= @max_per_client

        nil
      end

      def fill(slot, fiber, closer)
        return false unless slot

        slot.fiber = fiber
        slot.closer = closer
        true
      end

      def free(ticket)
        return unless @slots.delete(ticket)

        @per_client.delete(ticket.client_key) if (@per_client[ticket.client_key] -= 1).zero?
      end

      def start_draining
        return [] if @draining

        @draining = true
        @slots.each_value.filter_map(&:closer)
      end

      def close(closer)
        closer.call(SHUTDOWN_REASON)
      rescue StandardError
        # One stream failing to close must not leave the others open; the process is stopping anyway.
        nil
      end
    end
  end
end
