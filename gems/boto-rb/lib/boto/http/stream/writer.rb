# frozen_string_literal: true

require "json"

module Boto
  class Stream
    # The `events` object of a `stream { |events| ... }` block: writes SSE frames and closes the stream.
    class Writer
      RETRY_MS = 3000
      END_REASON = :end
      DEFAULT_CLOCK = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
      # Matched by class name so the core does not depend on protocol-http.
      CLIENT_FAILURES = %w[Errno::EPIPE Errno::ECONNRESET IOError Protocol::HTTP::RemoteError].freeze
      # Subscription close reasons mapped to the reason the stream closes with; anything else is a reconnect.
      SUBSCRIPTION_REASONS = {
        overflow: :overflow, pubsub: :pubsub, unavailable: :pubsub, shutdown: :shutdown, draining: :shutdown
      }.freeze

      attr_reader :reason, :last_id

      def initialize(io:, events:, route:, heartbeat:, deadline:, last_id: nil,
                     clock: DEFAULT_CLOCK, observer: NullObserver, on_close: nil)
        @io = io
        @events = events
        @route = route
        @heartbeat_seconds = heartbeat
        @deadline = deadline
        @last_id = last_id
        @clock = clock
        @observer = observer
        @on_close = on_close
        @reason = nil
      end

      def open
        raise_closed! unless deliver(Format.retry_frame(RETRY_MS))
        nil
      end

      def emit(name, data, id: nil)
        deliver_event(name, id) { @events.fetch(name).serialize(data) }
      end

      # The idle callback checks the deadline too, so max_duration can be late by up to one heartbeat interval.
      def heartbeat
        check_open!
        raise_closed! unless deliver(Format::HEARTBEAT)
        nil
      end

      # frame: turns each message into the data of an event named after the message itself, for streams without
      # declared events (the views); without it, the message's event must be declared and its schema encodes the data.
      def forward(subscription, after: nil, frame: nil)
        subscription.each(idle: -> { heartbeat }, idle_every: @heartbeat_seconds) do |message|
          forward_message(message, after, frame)
        end
        @observer.overflow(@route) if subscription.close_reason == :overflow
        close_with(SUBSCRIPTION_REASONS.fetch(subscription.close_reason, END_REASON))
        raise_closed!
      end

      def close(reconnect: false)
        return if closed?

        deliver(Format::END_EVENT) unless reconnect
        close_with(END_REASON)
        nil
      end

      def finish = close(reconnect: false)

      def shutdown!(reason)
        close_with(reason)
        nil
      end

      def closed? = !@reason.nil?

      private

      # Channel messages carry JSON (String keys, ISO 8601 times), so they are coerced before serializing.
      def forward_message(message, after, frame)
        return if after_cursor?(message.id, after)
        return deliver_frame(message.event, message.id) { frame.call(message) } if frame

        # The channel contract belongs to the project: an undeclared event is skipped, not an error.
        return unless @events.key?(message.event)

        schema = @events.fetch(message.event)
        deliver_event(message.event, message.id) { schema.serialize(schema.coerce(message.data)) }
      end

      def after_cursor?(id, after)
        after.is_a?(Integer) && id.is_a?(Integer) && id <= after
      end

      def deliver_event(name, id, &)
        check_open!
        raise ArgumentError, "undeclared event: #{name.inspect}" unless @events.key?(name)

        deliver_frame(name, id, &)
      end

      def deliver_frame(name, id)
        check_open!
        raise ArgumentError, "invalid event id: #{id.inspect}" unless Format.valid_id?(id)

        json = encode { yield }
        raise_closed! unless deliver(Format.event_frame(name, json, id))
        @last_id = id unless id.nil?
        @observer.event_sent(@route)
        nil
      end

      def encode
        JSON.generate(yield)
      rescue StandardError
        @observer.serialization_failed(@route)
        raise
      end

      def check_open!
        raise_closed! if closed?
        return if @clock.call < @deadline

        # No boto.end here: the client reconnects and the next stream gets a new deadline.
        close_with(:max_duration)
        raise_closed!
      end

      def raise_closed! = raise(Closed.new(@reason))

      # Returns false when the write failed; the writer is then closed with :client.
      def deliver(frame)
        @io.write(frame)
        @io.flush
        true
      rescue StandardError => error
        raise unless client_failure?(error)

        @observer.write_failed(@route)
        close_with(:client)
        false
      end

      # Ancestors too, so EOFError (an IOError) or a subclass of RemoteError counts as the client leaving.
      def client_failure?(error) = error.class.ancestors.any? { |klass| CLIENT_FAILURES.include?(klass.name) }

      def close_with(reason)
        return if closed?

        @reason = reason
        @on_close&.call(reason)
        nil
      end
    end
  end
end
