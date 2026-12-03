# frozen_string_literal: true

require "uri"

module Boto
  module Redis
    # Pub/sub over Redis, shared by the processes of one solution. Needs a Fiber scheduler: start reads with Fiber.schedule.
    # The URL never reaches errors or inspect: only host:port is described.
    class PubSubStore
      DEFAULT_TIMEOUT = 1
      DEFAULT_POOL_SIZE = 20
      # Messages published before Redis confirms a SUBSCRIBE are lost, so subscribe waits for it up to this long.
      SUBSCRIBE_TIMEOUT = 2
      NO_SUBSCRIPTIONS = [].freeze
      MESSAGE_KIND = "message"
      CONFIRMATION_KIND = "subscribe"
      FAILURES = [::RedisClient::Error, ConnectionPool::TimeoutError].freeze
      PREFIX_TEMPLATE = "boto:pubsub:%s:"

      def initialize(url:, solution:, timeout: DEFAULT_TIMEOUT, pool_size: DEFAULT_POOL_SIZE)
        url = url.call if url.respond_to?(:call)
        validate!(url, solution, timeout, pool_size)

        @endpoint = endpoint_of(url)
        @prefix = (PREFIX_TEMPLATE % solution).freeze
        @config = ::RedisClient.config(url: url, connect_timeout: timeout, write_timeout: timeout)
        @pool = @config.new_pool(size: pool_size, timeout: timeout)
        @subscriptions = {}
        @pending = {}
        @subscriber = nil
        @available = true
        @mutex = Mutex.new
        @write_mutex = Mutex.new
      end

      # Opens the subscription connection of this process and starts its reader.
      def start
        return self if @subscriber

        subscriber = open_subscriber
        @subscriber = subscriber
        Fiber.schedule { read_events(subscriber) }
        self
      end

      def available? = @available

      # Waits for Redis to confirm the SUBSCRIBE of the channels it does not already hear.
      def subscribe(channels, queue_size:)
        raise ArgumentError, "subscribe needs at least one channel" if channels.empty?

        subscription = PubSub::Subscription.new(channels: channels.uniq, queue_size: queue_size, on_close: method(:forget))
        await(attach(subscription))
        subscription
      rescue PubSub::Unavailable
        subscription.close(:pubsub)
        raise
      end

      # Returns what the PUBLISH reply says: the subscribers of the channel in every process.
      def publish(channel, payload)
        pool = @pool or raise PubSub::Unavailable, @endpoint
        pool.call("PUBLISH", wire_name(channel), payload)
      rescue *FAILURES
        raise PubSub::Unavailable, @endpoint
      end

      def drain
        @mutex.synchronize { @available = false }
        nil
      end

      def stop
        drain
        close_all(:shutdown)
        close_connections
        nil
      end

      private

      def validate!(url, solution, timeout, pool_size)
        raise ArgumentError, "url must be a String" unless url.is_a?(String)
        raise ArgumentError, "solution must be a non-empty String" unless solution.is_a?(String) && !solution.empty?
        raise ArgumentError, "timeout must be a positive Numeric" unless timeout.is_a?(Numeric) && timeout.positive?
        raise ArgumentError, "pool_size must be a positive Integer" unless pool_size.is_a?(Integer) && pool_size.positive?
      end

      # endpoint_of runs before any client parses the URL: parse errors echo the whole URL.
      def endpoint_of(url)
        uri = URI(url)
        uri.host ? "#{uri.host}:#{uri.port}" : uri.scheme
      rescue URI::Error
        raise ArgumentError, "url is not a valid Redis URL"
      end

      def open_subscriber
        @config.new_client.pubsub
      rescue ::RedisClient::Error
        raise PubSub::Unavailable, @endpoint
      end

      def wire_name(channel) = "#{@prefix}#{channel}"

      def logical_name(wire) = wire.delete_prefix(@prefix)

      # Registers under the write lock, so the SUBSCRIBE and UNSUBSCRIBE of a channel reach Redis in decision order.
      def attach(subscription)
        @write_mutex.synchronize do
          fresh, confirmations = @mutex.synchronize { register(subscription) }
          write_command("SUBSCRIBE", fresh) unless fresh.empty?
          confirmations
        end
      end

      # Returns [channels that need a SUBSCRIBE, confirmations to wait for].
      def register(subscription)
        raise PubSub::Unavailable, "not accepting subscriptions" unless @available

        channels = subscription.channels
        fresh = channels.reject { |channel| @subscriptions.key?(channel) }
        channels.each { |channel| (@subscriptions[channel] ||= []) << subscription }
        fresh.each { |channel| @pending[channel] = Confirmation.new }
        [fresh, channels.filter_map { |channel| @pending[channel] }]
      end

      def await(confirmations)
        deadline = monotonic_now + SUBSCRIBE_TIMEOUT
        return if confirmations.all? { |confirmation| confirmation.wait([deadline - monotonic_now, 0].max) }

        raise PubSub::Unavailable.new("subscribe not confirmed by #{@endpoint}")
      end

      def monotonic_now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      # Runs from Subscription#close, outside any lock of the subscription.
      def forget(subscription)
        @write_mutex.synchronize do
          emptied = @mutex.synchronize { detach(subscription) }
          unsubscribe(emptied) unless emptied.empty?
        end
      end

      # Returns the channels left without local subscribers.
      def detach(subscription)
        subscription.channels.each_with_object([]) do |channel, emptied|
          list = @subscriptions[channel]
          next unless list&.delete(subscription) && list.empty?

          @subscriptions.delete(channel)
          @pending.delete(channel)
          emptied << channel
        end
      end

      # Without a live connection the reader already closed everything, so the failure is not raised again.
      def unsubscribe(channels)
        write_command("UNSUBSCRIBE", channels)
      rescue PubSub::Unavailable
        nil
      end

      def write_command(name, channels)
        raise PubSub::Unavailable, "not started" unless @subscriber

        @subscriber.call_v([name, *channels.map { |channel| wire_name(channel) }])
      rescue ::RedisClient::Error
        raise PubSub::Unavailable, @endpoint
      end

      def read_events(subscriber)
        loop { deliver(subscriber.next_event) }
      rescue ::RedisClient::Error
        # shortcut: sem reconexão, task 15b. A queda fecha tudo com :pubsub e a store fica indisponível.
        lose_connection(subscriber)
      end

      def deliver(event)
        case event
        in [MESSAGE_KIND, String => wire, String => payload] then dispatch_message(logical_name(wire), payload)
        in [CONFIRMATION_KIND, String => wire, _] then confirm(logical_name(wire))
        else nil # timeouts (nil) and the acknowledgements of UNSUBSCRIBE
        end
      end

      def dispatch_message(channel, payload)
        targets = @mutex.synchronize { @subscriptions.fetch(channel, NO_SUBSCRIPTIONS).dup }
        return if targets.empty?

        message = PubSub.decode(channel, payload)
        targets.each { |subscription| subscription.push(message) }
      rescue JSON::ParserError
        # Only encode writes here; a payload it cannot parse is dropped without stopping the reader.
        nil
      end

      def confirm(channel)
        confirmation = @mutex.synchronize { @pending.delete(channel) }
        confirmation&.confirm
      end

      def lose_connection(subscriber)
        # stop closes the connection on purpose; that is not a loss.
        return unless subscriber.equal?(@subscriber)

        @subscriber = nil
        subscriber.close
        close_all(:pubsub)
      end

      def close_all(reason)
        subscriptions = @mutex.synchronize do
          @available = false
          @pending.each_value(&:abandon)
          @pending.clear
          @subscriptions.values.flatten.uniq
        end
        subscriptions.each { |subscription| subscription.close(reason) }
      end

      def close_connections
        subscriber, @subscriber = @subscriber, nil
        subscriber&.close
        pool, @pool = @pool, nil
        pool&.close
      end
    end
  end
end
