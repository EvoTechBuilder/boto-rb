# frozen_string_literal: true

require "json"

module Boto
  module WebSocket
    # Runs the `connect` block of a socket endpoint in a test, with no server and no reactor. The client's messages
    # come from `receives:`; what the socket sent is read back from #sent (events) and #errors (boto.error frames).
    class TestSocket
      # The socket a test runs. Its relay delivers what the subscription already holds: no reactor drains it later.
      class Relaying < Socket
        def relay(subscription, after: nil)
          while (message = subscription.pop(timeout: 0))
            relay_message(message, after)
          end
          nil
        rescue Boto::Stream::Closed
          nil
        end
      end

      # Stands in for Frames: serves the client's texts, then nothing (a client that left), and keeps what was written.
      class FakeFrames
        attr_reader :written, :close_code

        def initialize(receives)
          @texts = receives.map { |name, data| JSON.generate({ "event" => name.to_s, "data" => data }) }
          @written = []
        end

        def read = @texts.shift

        # Like Frames#write, returns false for a client that is gone; a fake client never is.
        def write(text) # rubocop:disable Naming/PredicateMethod
          @written << JSON.parse(text)
          true
        end

        def ping = true # rubocop:disable Naming/PredicateMethod

        # The first close is the one the client got; Socket keeps later ones from reaching here.
        def close(code)
          @close_code ||= code
          nil
        end
      end

      def initialize(endpoint_class, receives: [])
        raise ArgumentError, "#{endpoint_class} has no socket" unless endpoint_class.socket?

        endpoint_class.compile!
        @endpoint_class = endpoint_class
        @frames = FakeFrames.new(receives)
        @reason = nil
      end

      attr_reader :reason

      def close_code = @frames.close_code

      def run(pending)
        raise ArgumentError, "#{@endpoint_class} must return connect { |socket| ... }" unless pending.is_a?(Pending)

        socket = build_socket
        run_block(socket, pending)
        @reason = socket.reason
        raise socket.failure if socket.failure

        self
      end

      def sent = written_events.map { |frame| [frame["event"].to_sym, frame["data"]] }

      def errors = written_errors.map { |frame| frame["data"] }

      private

      def build_socket
        Relaying.new(frames: @frames, contract: @endpoint_class.socket_contract, route: @endpoint_class.name,
                     deadline: Float::INFINITY)
      end

      def run_block(socket, pending)
        pending.block.call(socket)
        socket.close
      rescue Boto::Stream::Closed
        nil
      ensure
        pending.subscriptions.each(&:close)
      end

      def written_events = @frames.written.reject { |frame| frame["event"] == Socket::ERROR_EVENT }

      def written_errors = @frames.written.select { |frame| frame["event"] == Socket::ERROR_EVENT }
    end
  end
end
