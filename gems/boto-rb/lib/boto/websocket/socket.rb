# frozen_string_literal: true

require "json"

module Boto
  module WebSocket
    # The object a `connect { |socket| }` block receives: reads client messages, emits events and relays
    # subscriptions. The first close wins; later ones are no-ops.
    class Socket
      NORMAL = 1000
      GOING_AWAY = 1001
      INVALID_PAYLOAD = 1007
      INTERNAL_ERROR = 1011
      TRY_AGAIN_LATER = 1013
      ERROR_EVENT = "boto.error"
      CLIENT_FAILURES = (Boto::Stream::Writer::CLIENT_FAILURES + ["IO::TimeoutError"]).freeze
      # Subscription close reasons mapped to the close code and reason of the socket; others only end the relay.
      RELAY_CLOSES = {
        overflow: [TRY_AGAIN_LATER, :overflow], pubsub: [TRY_AGAIN_LATER, :pubsub],
        unavailable: [TRY_AGAIN_LATER, :pubsub], shutdown: [GOING_AWAY, :shutdown], draining: [GOING_AWAY, :shutdown]
      }.freeze

      attr_reader :reason, :failure

      def initialize(frames:, contract:, route:, deadline:, clock: Boto::Stream::Writer::DEFAULT_CLOCK,
                     observer: Boto::Stream::NullObserver)
        @frames = frames
        @sends = contract.sends
        @inbound = Inbound.new(contract.receives)
        @route = route
        @deadline = deadline
        @clock = clock
        @observer = observer
        @reason = nil
        @failure = nil
      end

      def each(&block)
        raise ArgumentError, "each needs a block" unless block

        until closed?
          return shutdown!(GOING_AWAY, :max_duration) if expired?

          text = read_text
          return unless text

          handle(@inbound.call(text), &block)
        end
        nil
      end

      def emit(name, data, id: nil)
        schema = @sends.fetch(name) { raise ArgumentError, "undeclared event: #{name.inspect}" }
        raise ArgumentError, "invalid event id: #{id.inspect}" unless Message.valid_id?(id)

        check_open!
        raise_closed! unless write_frame(encode(schema, name, data, id))
        @observer.event_sent(@route)
        nil
      end

      # Returns at once; the subscription is drained by a fiber that emits what the contract sends.
      def relay(subscription, after: nil)
        Fiber.schedule { relay_loop(subscription, after) }
        nil
      end

      # reconnect: true closes with 1001, so the generated client asks for the connection again (same as SSE).
      def close(reconnect: false) = shutdown!(reconnect ? GOING_AWAY : NORMAL, :end)

      # Called by the connection's heartbeat: a silent client still ends at max_duration, a live one gets a ping.
      def heartbeat
        return if closed?
        return shutdown!(GOING_AWAY, :max_duration) if expired?

        deliver { @frames.ping }
        nil
      end

      def closed? = !@reason.nil?

      def shutdown!(code, reason)
        return if closed?

        @reason = reason
        @frames.close(code)
        nil
      end

      private

      def expired? = @clock.call >= @deadline

      def handle(result, &)
        case result
        when nil then shutdown!(INVALID_PAYLOAD, :error)
        when Inbound::Rejection then reject(result)
        else yield result
        end
      end

      def reject(rejection)
        data = { "event" => rejection.event, "errors" => rejection.errors }
        write_frame(JSON.generate({ "event" => ERROR_EVENT, "data" => data }))
      end

      def read_text
        text = @frames.read
        shutdown!(GOING_AWAY, :client) unless text
        text
      rescue Boto::WebSocket::Violation => e
        shutdown!(e.code, :error)
        nil
      rescue StandardError => e
        raise unless client_failure?(e)

        shutdown!(GOING_AWAY, :client)
        nil
      end

      def encode(schema, name, data, id)
        frame = { "event" => name.to_s, "data" => schema.serialize(data) }
        frame["id"] = id unless id.nil?
        JSON.generate(frame)
      rescue StandardError
        @observer.serialization_failed(@route)
        raise
      end

      def write_frame(text) = deliver { @frames.write(text) }

      # Returns false when the client is gone; the socket is then closed with :client.
      def deliver
        return true if yield

        client_gone!
        false
      rescue StandardError => e
        raise unless client_failure?(e)

        client_gone!
        false
      end

      # 1001, not 1000: a client that only slept must reconnect, and the generated client stops on 1000.
      def client_gone!
        @observer.write_failed(@route)
        shutdown!(GOING_AWAY, :client)
      end

      def check_open!
        raise_closed! if closed?
        return unless expired?

        shutdown!(GOING_AWAY, :max_duration)
        raise_closed!
      end

      def raise_closed! = raise(Boto::Stream::Closed, @reason)

      def client_failure?(error) = error.class.ancestors.any? { |klass| CLIENT_FAILURES.include?(klass.name) }

      def relay_loop(subscription, after)
        subscription.each { |message| relay_message(message, after) }
        finish_relay(subscription.close_reason)
      rescue Boto::Stream::Closed
        nil
      rescue StandardError => e
        @failure = e
        shutdown!(INTERNAL_ERROR, :error)
      end

      def relay_message(message, after)
        return if Message.after_cursor?(message.id, after)

        schema = @sends[message.event]
        return unless schema

        emit(message.event, schema.coerce(message.data), id: message.id)
      end

      def finish_relay(subscription_reason)
        @observer.overflow(@route) if subscription_reason == :overflow
        code, reason = RELAY_CLOSES[subscription_reason]
        shutdown!(code, reason) if code
      end
    end
  end
end
