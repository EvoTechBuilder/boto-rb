# frozen_string_literal: true

require "timeout"

module Boto
  module WebSocket
    # The Rack body of an endpoint with `socket`. The server calls #call(io) and #close, never #each. #call runs the
    # `connect` block over the io and releases everything it opened, whatever the way it ends.
    class Connection
      GOING_AWAY = Socket::GOING_AWAY
      INTERNAL_ERROR = Socket::INTERNAL_ERROR
      # A write stuck on a client that does not read holds the Frames mutex, so the io is closed this long after a
      # drain began, without waiting for that mutex.
      CLOSE_GRACE = 1
      # Closing a TCP socket with unread bytes sends a reset, which erases the close frame on its way to the client:
      # it would see 1006 and reconnect forever instead of reading the code.
      # shortcut: a client still sending after LINGER seconds may miss the code; raise it if slow uploads need it
      LINGER = 1
      LINGER_CHUNK = 16 * 1024

      def initialize(contract:, route:, block:, subscriptions:, ticket:, registry:, limits:, heartbeat:, deadline:,
                     error_output:, observer: Boto::Stream::NullObserver, clock: Boto::Stream::Writer::DEFAULT_CLOCK,
                     linger: LINGER)
        @contract = contract
        @route = route
        @block = block
        @subscriptions = subscriptions
        @ticket = ticket
        @registry = registry
        @limits = limits
        @heartbeat_every = heartbeat
        @deadline = deadline
        @error_output = error_output
        @observer = observer
        @clock = clock
        @linger = linger
        @started_at = @clock.call
        @socket = nil
        @heartbeat = nil
        @io = nil
        @running = false
        @opened = false
        @closed = false
      end

      def call(io)
        @running = true
        @io = io
        @socket = build_socket(io)
        # Attached before opened: a drain that already started closes this connection right away.
        @registry.attach(@ticket, Fiber.current, method(:interrupt))
        @opened = true
        @observer.opened(@route, resumed: false)
        @heartbeat = Heartbeat.new(socket: @socket, every: @heartbeat_every, wake: method(:close_io)).start
        run_block
      ensure
        @heartbeat&.stop
        discard_input unless @socket.nil? || @socket.reason == :client
        @running = false
        close(@socket&.reason || Boto::Stream::Writer::END_REASON)
        close_io
      end

      # Idempotent: only the first call releases the ticket and notifies the observer. While #call runs, the server's
      # close is ignored, so the slot stays taken until the block really ends and a drain still sees the connection.
      def close(reason = Boto::Stream::Writer::END_REASON)
        return if @closed || @running

        @closed = true
        close_subscriptions(reason)
        @registry.release(@ticket)
        @observer.closed(@route, reason, @clock.call - @started_at) if @opened
        nil
      end

      private

      def build_socket(io)
        frames = Frames.new(io:, max_message_size: @limits.max_message_size,
                            messages_per_second: @limits.messages_per_second)
        Socket.new(frames:, contract: @contract, route: @route, deadline: @deadline, clock: @clock,
                   observer: @observer)
      end

      def run_block
        @block.call(@socket)
        @socket.close
      rescue Boto::Stream::Closed
        nil
      rescue StandardError, NotImplementedError => e
        report_failure(e)
        @socket.shutdown!(INTERNAL_ERROR, :error)
      ensure
        report_failure(@socket.failure) if @socket.failure
      end

      # Ends our side and discards what the client still sends, until it closes too. A drain closes the io meanwhile.
      def discard_input
        io = @io or return
        buffer = +""
        Timeout.timeout(@linger) do
          io.close_write
          loop { io.readpartial(LINGER_CHUNK, buffer) }
        end
      rescue StandardError
        # The end of the stream, the timeout or a client that is already gone: the io is closed right after.
        nil
      end

      # Called by the registry on drain, once per connection and in turn. It must not block: a stuck client would
      # delay every other connection. With a scheduler the work goes to fibers.
      def interrupt(reason)
        return interrupt_now(reason) unless Fiber.scheduler

        Fiber.schedule { interrupt_now(reason) }
        Fiber.schedule do
          sleep(CLOSE_GRACE)
          close_io
        end
        nil
      end

      def interrupt_now(reason)
        @socket.shutdown!(GOING_AWAY, reason)
        close_subscriptions(reason)
        close_io
      end

      def close_subscriptions(reason)
        @subscriptions.each { |subscription| subscription.close(reason) unless subscription.closed? }
      end

      # The message stays out of the client's stream: only the log gets the class, text and backtrace.
      def log_error(error)
        @error_output.puts(["socket #{@route} failed: #{error.class}: #{error.message}", *error.backtrace])
      end

      # The observer hears of the failure too, as it does for an SSE stream.
      def report_failure(error)
        log_error(error)
        @observer.failed(@route, error)
      end

      def close_io
        io = @io
        @io = nil
        io&.close
      rescue StandardError
        # The client may already be gone; the connection is closed either way.
        nil
      end
    end
  end
end
