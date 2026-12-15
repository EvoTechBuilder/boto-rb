# frozen_string_literal: true

module Boto
  module Database
    # Tells subscribers the SQL and the duration (seconds) of every statement, so the monitor can trace it.
    # The pools are only instrumented while someone subscribes: without subscribers they pay nothing.
    module QueryHook
      Subscriber = Data.define(:callable)

      @subscribers = [].freeze
      @pools = [].freeze
      @feeds = {}
      @lock = Mutex.new

      # Subscribers are kept in a frozen Array that is replaced on each change, so a query reads it without a lock.
      class << self
        def subscribe(callable)
          raise ArgumentError, "query hook: subscriber must respond to call" unless callable.respond_to?(:call)

          subscriber = Subscriber.new(callable)
          @lock.synchronize do
            first = !subscribed?
            @subscribers = [*@subscribers, subscriber].freeze
            @pools.each { feed(it) } if first
          end
          subscriber
        end

        def unsubscribe(handle)
          @lock.synchronize do
            @subscribers = @subscribers.reject { it.equal?(handle) }.freeze
            @pools.each { unfeed(it) } unless subscribed?
          end
        end

        def subscribed? = !@subscribers.empty?

        # Called by the :database plugin when it opens the pool of a project.
        def watch(pool)
          @lock.synchronize do
            @pools = [*@pools, pool].freeze
            feed(pool) if subscribed?
          end
        end

        def unwatch(pool)
          @lock.synchronize do
            @pools = @pools.reject { it.equal?(pool) }.freeze
            unfeed(pool)
          end
        end

        def notify(sql, seconds)
          @subscribers.each { deliver(it.callable, sql, seconds) }
        end

        private

        def feed(pool)
          @feeds[pool] = pool.instrument { |sql, seconds| notify(sql, seconds) }
        end

        def unfeed(pool)
          handle = @feeds.delete(pool)
          pool.unsubscribe(handle) if handle
        end

        # A subscriber error must not fail the query it observes, so it is dropped here on purpose.
        def deliver(callable, sql, seconds)
          callable.call(sql, seconds)
        rescue StandardError
          nil
        end
      end
    end
  end
end
