# frozen_string_literal: true

module Boto
  class App
    # Answers a socket endpoint once it returned WebSocket::Pending: checks the upgrade (426 or 400), takes the same
    # slot an SSE stream takes (or refuses with 503 or 429), then returns the handshake headers and the Connection
    # that runs the connect block. The handshake is checked after the call, so a plain GET gets the call's answer.
    # The 200 is the Rack 3 answer to an upgrade: the server turns it into 101 because the env has "rack.protocol".
    class SocketResponse
      NOT_PENDING_MESSAGE = "%<endpoint>s declares a socket, so it must return connect { |socket| ... }"

      # sockets: the WebSocket settings (origins, message limits); settings: the streams settings (heartbeat, deadline).
      def initialize(settings:, sockets:, stream_response:, error_output:, clock: Stream::Writer::DEFAULT_CLOCK)
        @settings = settings
        @sockets = sockets
        @stream_response = stream_response
        @error_output = error_output
        @clock = clock
      end

      def call(entry, pending, env)
        unless pending.instance_of?(WebSocket::Pending)
          raise Boto::Schema::OutputError, format(NOT_PENDING_MESSAGE, endpoint: entry.endpoint.name)
        end

        check_handshake!(pending, env)
        ticket = @stream_response.admit(entry, pending, env)
        [200, WebSocket::Handshake.headers(env), connection_for(entry, pending, ticket, env)]
      end

      private

      # The pending adopted the subscriptions of the call, so a refused handshake closes them here.
      def check_handshake!(pending, env)
        WebSocket::Handshake.check!(env)
      rescue Boto::Error
        pending.subscriptions.each(&:close)
        raise
      end

      def connection_for(entry, pending, ticket, env)
        WebSocket::Connection.new(
          contract: entry.socket, route: entry.route, block: pending.block,
          subscriptions: pending.live_subscriptions(env),
          ticket:, registry: @stream_response.registry, limits: @sockets, heartbeat: @settings.heartbeat,
          deadline: @clock.call + @settings.max_duration, error_output: @error_output,
          observer: @stream_response.observer, clock: @clock
        )
      end
    end
  end
end
