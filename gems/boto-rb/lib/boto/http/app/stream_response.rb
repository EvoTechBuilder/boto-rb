# frozen_string_literal: true

module Boto
  class App
    # Answers an SSE endpoint once it returned Stream::Pending: reserves a slot in the Registry, or refuses the request
    # (503 or 429, as JSON, with Retry-After), then returns the SSE headers and the Stream that runs the block.
    class StreamResponse
      CONTENT_TYPE = "text/event-stream"
      # shortcut: one fixed Retry-After for every refusal; the client backs off on its own after it, no adaptive value.
      RETRY_AFTER = 5
      REFUSAL_DETAILS = {
        Stream::Registry::REFUSED_DRAINING => "server is draining",
        Stream::Registry::REFUSED_MAX_CONNECTIONS => "too many open streams",
        Stream::Registry::REFUSED_MAX_PER_CLIENT => "too many open streams for this client"
      }.freeze
      NOT_PENDING_MESSAGE = "%<endpoint>s declares events, so it must return stream { |events| ... }"

      attr_reader :registry
      # Read on every stream, so the observer can be set after the boot (the telemetry plugin does it on start).
      attr_accessor :observer

      def initialize(settings:, error_output:, client_ip:, clock: Stream::Writer::DEFAULT_CLOCK)
        @settings = settings
        @error_output = error_output
        @client_ip = client_ip
        @clock = clock
        @observer = Stream::NullObserver
        @registry = Stream::Registry.new(max_connections: settings.max_connections,
                                         max_per_client: settings.max_per_client)
      end

      # A WebSocket::Pending is a Stream::Pending too, so the class is compared exactly.
      def call(entry, pending, env)
        unless pending.instance_of?(Stream::Pending)
          raise Boto::Schema::OutputError, format(NOT_PENDING_MESSAGE, endpoint: entry.endpoint.name)
        end

        ticket = admit(entry, pending, env)
        [200, headers, stream_for(entry, pending, ticket, env)]
      end

      # Takes a slot for the stream or the socket and returns its ticket, or refuses the request (503 or 429).
      def admit(entry, pending, env)
        ticket = @registry.reserve(entry.route, client_key(env))
        return ticket unless ticket.is_a?(Symbol)

        refuse(entry, pending, ticket)
      end

      def drain! = @registry.drain!

      private

      # The principal when there is one; otherwise the client address, so anonymous clients share one limit each.
      def client_key(env) = env[Endpoint::PRINCIPAL_KEY] || @client_ip.call(env)

      def headers
        { "content-type" => CONTENT_TYPE, "cache-control" => "no-cache", "x-accel-buffering" => "no" }
      end

      # The subscriptions were adopted by the pending block, so the refusal closes them here.
      def refuse(entry, pending, reason)
        pending.subscriptions.each(&:close)
        @observer.rejected(entry.route, reason)
        raise refusal_error(reason)
      end

      def refusal_error(reason)
        detail = REFUSAL_DETAILS.fetch(reason)
        per_client = reason == Stream::Registry::REFUSED_MAX_PER_CLIENT
        return Boto::Error::TooManyRequests.new(RETRY_AFTER, detail) if per_client

        Boto::Error::ServiceUnavailable.new(detail, retry_after: RETRY_AFTER)
      end

      def stream_for(entry, pending, ticket, env)
        Stream.new(entry: entry, block: pending.block, subscriptions: pending.live_subscriptions(env), ticket: ticket,
                   registry: @registry, writer_options: writer_options(env))
      end

      def writer_options(env)
        {
          heartbeat: @settings.heartbeat, deadline: @clock.call + @settings.max_duration,
          last_id: Stream::LastEventId.parse(env["HTTP_LAST_EVENT_ID"]), error_output: @error_output,
          observer: @observer, clock: @clock
        }
      end
    end
  end
end
