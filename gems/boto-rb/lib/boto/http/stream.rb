# frozen_string_literal: true

module Boto
  # The Rack 3 streaming body of an SSE endpoint. Falcon calls #call(io) and #close, never #each.
  class Stream
    # Writer options that the App passes but the Writer does not take; the stream keeps them.
    STREAM_OPTIONS = %i[error_output].freeze
    FAILED_REASON = :error

    def initialize(entry:, block:, subscriptions:, ticket:, registry:, writer_options:)
      @route = entry.route
      @events = entry.events
      @block = block
      @subscriptions = subscriptions
      @ticket = ticket
      @registry = registry
      @error_output = writer_options.fetch(:error_output)
      @writer_options = writer_options.except(*STREAM_OPTIONS)
      @observer = @writer_options.fetch(:observer, NullObserver)
      @clock = @writer_options.fetch(:clock, Writer::DEFAULT_CLOCK)
      @started_at = @clock.call
      @writer = nil
      @io = nil
      @closed = false
      @running = false
      @opened = false
    end

    def call(io)
      @running = true
      @io = io
      @writer = Writer.new(io:, events: @events, route: @route, **@writer_options)
      # Attached before open: a drain that already started closes this stream right away.
      @registry.attach(@ticket, Fiber.current, method(:interrupt))
      @writer.open
      # After open, so a client that left before the first frame is not counted as opened.
      @opened = true
      @observer.opened(@route, resumed: !@writer.last_id.nil?)
      @block.call(@writer)
      @writer.finish
    rescue Closed
      nil
    rescue StandardError => e
      log_error(e)
      @observer.failed(@route, e)
      @writer&.shutdown!(FAILED_REASON)
    ensure
      @running = false
      close(@writer&.reason || Writer::END_REASON)
      close_io
    end

    # Idempotent: only the first call releases the ticket and notifies the observer. While #call runs, the server's
    # close (it closes the body once the output ends) is ignored: the slot stays taken until the block really returns,
    # so a drain still sees the stream and can cut it.
    def close(reason = Writer::END_REASON)
      return if @closed || @running

      @closed = true
      close_subscriptions(reason)
      @registry.release(@ticket)
      # Only a stream the observer saw open is reported closed, so its gauge of open streams never drifts.
      @observer.closed(@route, reason, @clock.call - @started_at) if @opened
      nil
    end

    private

    # Called by the registry on drain, from another fiber: it wakes the one blocked in a write or a queue.
    def interrupt(reason)
      @writer.shutdown!(reason)
      close_subscriptions(reason)
      close_io
    end

    def close_subscriptions(reason)
      @subscriptions.each { |subscription| subscription.close(reason) unless subscription.closed? }
    end

    # The message stays out of the client's stream: only the log gets the class, text and backtrace.
    def log_error(error)
      @error_output.puts(["stream #{@route} failed: #{error.class}: #{error.message}", *error.backtrace])
    end

    def close_io
      io = @io
      @io = nil
      io&.close
    rescue StandardError
      # The client may already be gone; the stream is closed either way.
      nil
    end
  end
end
