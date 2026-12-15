# frozen_string_literal: true

module Boto
  module Orm
    # Subscribers get (sql, seconds) after each statement, failed ones included. Without subscribers a statement only pays the empty check.
    class Instrumentation
      def initialize
        @subscribers = []
      end

      # The callable itself is the handle for unsubscribe.
      def subscribe(callable)
        @subscribers << callable
        callable
      end

      def unsubscribe(handle)
        @subscribers.delete(handle)
      end

      def measure(sql)
        return yield if @subscribers.empty?

        started = clock
        begin
          yield
        ensure
          # A failed statement is reported too: its time is what a trace of the failure needs.
          notify(sql, clock - started)
        end
      end

      private

      def clock
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end

      def notify(sql, seconds)
        @subscribers.each { deliver(it, sql, seconds) }
      end

      def deliver(subscriber, sql, seconds)
        subscriber.call(sql, seconds)
      rescue StandardError
        # A broken subscriber must not fail the query it only observes.
        nil
      end
    end
  end
end
