# frozen_string_literal: true

module Boto
  module Database
    # Tells subscribers the SQL and the duration (seconds) of every statement, so the monitor can trace it.
    module QueryHook
      Subscriber = Data.define(:callable)

      @subscribers = [].freeze
      @lock = Mutex.new

      # Subscribers are kept in a frozen Array that is replaced on each change, so a query reads it without a lock.
      class << self
        def subscribe(callable)
          raise ArgumentError, "query hook: subscriber must respond to call" unless callable.respond_to?(:call)

          subscriber = Subscriber.new(callable)
          @lock.synchronize { @subscribers = [*@subscribers, subscriber].freeze }
          subscriber
        end

        def unsubscribe(handle)
          @lock.synchronize { @subscribers = @subscribers.reject { _1.equal?(handle) }.freeze }
        end

        def subscribed? = !@subscribers.empty?

        def notify(sql, seconds)
          @subscribers.each { deliver(_1.callable, sql, seconds) }
        end

        private

        # A subscriber error must not fail the query it observes, so it is dropped here on purpose.
        def deliver(callable, sql, seconds)
          callable.call(sql, seconds)
        rescue StandardError
          nil
        end
      end

      # Extends the Sequel::Database that the :database plugin opens. Sequel routes every statement through
      # log_connection_yield, so this is the one place to time them; without subscribers it adds one check.
      module DatabaseExtension
        def log_connection_yield(sql, conn, args = nil)
          return super unless QueryHook.subscribed?

          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          begin
            super
          ensure
            QueryHook.notify(sql, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
          end
        end
      end
    end
  end
end
