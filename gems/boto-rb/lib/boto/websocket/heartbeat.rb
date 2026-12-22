# frozen_string_literal: true

module Boto
  module WebSocket
    # Pings an open socket every `every` seconds and checks its deadline, so a client that sends nothing still ends
    # at max_duration: the reader is blocked until the client speaks. Runs in its own fiber; #stop ends it at once
    # by closing the queue it waits on, without cancelling the fiber.
    class Heartbeat
      def initialize(socket:, every:, wake:)
        @socket = socket
        @every = every
        @wake = wake
        @ticks = Thread::Queue.new
      end

      # Without a fiber scheduler there is no reactor to beat in (plain tests), so the heartbeat is skipped.
      def start
        Fiber.schedule { beat } if Fiber.scheduler
        self
      end

      def stop = @ticks.close

      private

      def beat
        loop do
          @ticks.pop(timeout: @every)
          return if @ticks.closed?

          @socket.heartbeat
          return @wake.call if @socket.closed?
        end
      end
    end
  end
end
