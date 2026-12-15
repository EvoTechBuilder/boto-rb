# frozen_string_literal: true

require "uri"

module Boto
  module Redis
    # Pub/sub over Redis, shared by the processes of one solution. The reader is a thread: the boot starts the plugins
    # before the server opens its reactor, and the reader must outlive every request.
    # The URL never reaches errors or inspect: only host:port is described.
    class PubSubStore
      include Reconnection

      DEFAULT_TIMEOUT = 1
      DEFAULT_POOL_SIZE = 20
      # Messages published before Redis confirms a SUBSCRIBE are lost, so subscribe waits for it up to this long.
      SUBSCRIBE_TIMEOUT = 2
      STOP_JOIN_TIMEOUT = 2
      NO_SUBSCRIPTIONS = [].freeze
      MESSAGE_KIND = "message"
      CONFIRMATION_KIND = "subscribe"
      FAILURES = [::RedisClient::Error, ConnectionPool::TimeoutError].freeze
      PREFIX_TEMPLATE = "boto:pubsub:%s:"
      # CLIENT SETNAME of every connection, so CLIENT LIST shows which solution opened it.
      CLIENT_NAME_TEMPLATE = "boto-pubsub-%s"
      # Named in errors before a lambda url is read on start.
      UNRESOLVED_ENDPOINT = "redis"

      def initialize(url:, solution:, timeout: DEFAULT_TIMEOUT, pool_size: DEFAULT_POOL_SIZE, backoff: Backoff.new)
        validate!(url, solution, timeout, pool_size)

        @prefix = (PREFIX_TEMPLATE % solution).freeze
        @client_name = format(CLIENT_NAME_TEMPLATE, solution)
        @timeout = timeout
        @pool_size = pool_size
        @endpoint = UNRESOLVED_ENDPOINT
        # A lambda is read on start, so building the app (boto check, boto openapi) needs no REDIS_URL.
        url.respond_to?(:call) ? @url_source = url : connect(url)
        @backoff = backoff
        @subscriptions = {}
        @pending = {}
        @subscriber = nil
        @reader = nil
        @connected = false
        @draining = false
        # Closed by drain, so a reconnect waiting for its delay wakes up at once.
        @drain_signal = Thread::Queue.new
        @mutex = Mutex.new
        @write_mutex = Mutex.new
      end

      # Opens the subscription connection of this process and starts its reader. Later calls do nothing, so
      # every project that starts the shared store keeps a single reader.
      # Also after a stop: the parent of a worker pool starts and stops its apps before the fork, and each worker starts
      # them again.
      def start
        return self if @reader

        @config ? reopen : connect(read_url)
        subscriber = adopt(open_subscriber)
        @reader = Thread.new { read_forever(subscriber) }
        self
      end

      # False while draining, and while the connection is lost and not back yet.
      def available? = !@draining && @connected

      # Waits for Redis to confirm the SUBSCRIBE of the channels it does not already hear.
      def subscribe(channels, queue_size:)
        raise ArgumentError, "subscribe needs at least one channel" if channels.empty?

        subscription = PubSub::Subscription.new(channels: channels.uniq, queue_size: queue_size,
                                                on_close: method(:forget))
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
        @mutex.synchronize { @draining = true }
        @drain_signal.close
        nil
      end

      def stop
        drain
        release(@subscriber)
        close_all(:shutdown)
        close_pool
        join_reader
        nil
      end

      private

      def validate!(url, solution, timeout, pool_size)
        raise ArgumentError, "url must be a String or a lambda" unless url.is_a?(String) || url.respond_to?(:call)
        raise ArgumentError, "solution must be a non-empty String" unless solution.is_a?(String) && !solution.empty?
        raise ArgumentError, "timeout must be a positive Numeric" unless timeout.is_a?(Numeric) && timeout.positive?
        return if pool_size.is_a?(Integer) && pool_size.positive?

        raise ArgumentError,
              "pool_size must be a positive Integer"
      end

      def read_url
        url = @url_source.call
        raise ArgumentError, "url must be a String" unless url.is_a?(String)

        url
      end

      def connect(url)
        @endpoint = endpoint_of(url)
        @config = ::RedisClient.config(url: url, connect_timeout: @timeout, write_timeout: @timeout, id: @client_name)
        @pool = @config.new_pool(size: @pool_size, timeout: @timeout)
      end

      def reopen
        @pool ||= @config.new_pool(size: @pool_size, timeout: @timeout)
        @mutex.synchronize { @draining = false }
        @drain_signal = Thread::Queue.new if @drain_signal.closed?
      end

      # endpoint_of runs before any client parses the URL: parse errors echo the whole URL.
      def endpoint_of(url)
        uri = URI(url)
        uri.host ? "#{uri.host}:#{uri.port}" : uri.scheme
      rescue URI::Error
        raise ArgumentError, "url is not a valid Redis URL"
      end

      def draining? = @draining

      # The closed connection and the drain signal end the reader's loop; the join only waits for it to return.
      def join_reader
        reader = @reader
        @reader = nil
        reader&.join(STOP_JOIN_TIMEOUT)
      end

      def open_subscriber
        @config.new_client.pubsub
      rescue ::RedisClient::Error
        raise PubSub::Unavailable, @endpoint
      end

      def adopt(subscriber)
        @mutex.synchronize do
          @subscriber = subscriber
          @connected = true
        end
        subscriber
      end

      # Clears the subscriber before closing it, so the reader can tell the close was on purpose.
      def release(subscriber)
        @mutex.synchronize do
          @subscriber = nil
          @connected = false
        end
        subscriber&.close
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
        raise PubSub::Unavailable, "not accepting subscriptions" unless available?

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

      def close_all(reason)
        subscriptions = @mutex.synchronize do
          @pending.each_value(&:abandon)
          @pending.clear
          @subscriptions.values.flatten.uniq
        end
        subscriptions.each { |subscription| subscription.close(reason) }
      end

      def close_pool
        pool = @pool
        @pool = nil
        pool&.close
      end
    end
  end
end
