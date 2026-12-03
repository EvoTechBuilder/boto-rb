# frozen_string_literal: true

module Boto
  module PubSub
    # Subscriptions of one process, shared by every project of the solution. Publishing decodes the payload once.
    class MemoryStore
      NO_SUBSCRIPTIONS = [].freeze

      def initialize
        @subscriptions = {}
        @mutex = Mutex.new
        @available = true
      end

      def start = self

      def available? = @available

      def channel_count = @mutex.synchronize { @subscriptions.size }

      def subscribe(channels, queue_size:)
        raise ArgumentError, "subscribe needs at least one channel" if channels.empty?

        subscription = Subscription.new(channels: channels.uniq, queue_size: queue_size, on_close: method(:forget))
        register(subscription)
      end

      # Returns how many subscriptions accepted the message.
      def publish(channel, payload)
        targets = @mutex.synchronize { @subscriptions.fetch(channel, NO_SUBSCRIPTIONS).dup }
        return 0 if targets.empty?

        message = PubSub.decode(channel, payload)
        targets.count { |subscription| subscription.push(message) }
      end

      def drain
        @mutex.synchronize { @available = false }
        nil
      end

      def stop
        closing = @mutex.synchronize do
          @available = false
          subscriptions = @subscriptions.values.flatten.uniq
          @subscriptions.clear
          subscriptions
        end
        closing.each { |subscription| subscription.close(:shutdown) }
        nil
      end

      private

      def register(subscription)
        @mutex.synchronize do
          raise Unavailable, "memory store is not accepting subscriptions" unless @available

          subscription.channels.each { |channel| (@subscriptions[channel] ||= []) << subscription }
        end
        subscription
      end

      # Runs from Subscription#close, outside the mutex, so it can take the lock itself.
      def forget(subscription)
        @mutex.synchronize do
          subscription.channels.each { |channel| remove(channel, subscription) }
        end
      end

      def remove(channel, subscription)
        list = @subscriptions[channel]
        return unless list

        list.delete(subscription)
        @subscriptions.delete(channel) if list.empty?
      end
    end
  end
end
