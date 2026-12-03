# frozen_string_literal: true

module Boto
  module PubSub
    # One subscriber's queue on its channels. Overflow closes it instead of blocking the publisher.
    class Subscription
      attr_reader :channels, :close_reason

      def initialize(channels:, queue_size:, on_close: nil)
        validate_queue_size!(queue_size)
        @channels = channels.map { |channel| channel.dup.freeze }.freeze
        @queue_size = queue_size
        @on_close = on_close
        @queue = Thread::Queue.new
        @mutex = Mutex.new
        @close_reason = nil
      end

      def closed? = !@close_reason.nil?

      def push(message)
        return false if closed?
        return overflow! if @queue.size >= @queue_size

        @queue.push(message)
        true
      rescue ClosedQueueError
        # shortcut: a close from another thread can land between the checks above and the push, no-op is the answer.
        false
      end

      def pop(timeout: nil) = @queue.pop(timeout: timeout)

      def each(idle: nil, idle_every: nil)
        raise ArgumentError, "each needs a block" unless block_given?

        until closed?
          message = pop(timeout: idle_every)
          if message
            yield message
          elsif !closed?
            idle&.call
          end
        end
        nil
      end

      def close(reason = :closed)
        return self unless mark_closed(reason)

        @queue.close
        @queue.clear
        @on_close&.call(self)
        self
      end

      private

      def overflow!
        close(:overflow)
        false
      end

      # Only the first close wins, so the reason and on_close are set once.
      def mark_closed(reason)
        @mutex.synchronize do
          next false if closed?

          @close_reason = reason
          true
        end
      end

      def validate_queue_size!(size)
        return if size.is_a?(Integer) && size.positive?

        raise ArgumentError, "queue_size must be a positive Integer, got #{size.inspect}"
      end
    end
  end
end
