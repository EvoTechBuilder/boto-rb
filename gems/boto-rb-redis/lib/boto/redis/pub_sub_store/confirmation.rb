# frozen_string_literal: true

module Boto
  module Redis
    class PubSubStore
      # Holds the subscribers of one channel until the reader sees Redis confirm its SUBSCRIBE.
      # Closing the queue wakes every waiter at once, so one confirmation releases all of them.
      class Confirmation
        def initialize
          @queue = Thread::Queue.new
          @confirmed = false
        end

        def confirm
          @confirmed = true
          @queue.close
        end

        def abandon = @queue.close

        # Returns true when the confirmation came before the timeout (seconds).
        def wait(timeout)
          @queue.pop(timeout: timeout)
          @confirmed
        end
      end
    end
  end
end
