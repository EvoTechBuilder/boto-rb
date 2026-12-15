# frozen_string_literal: true

require "test_helper"
require "async"

module Boto
  module PubSub
    class SubscriptionTest < Minitest::Test
      QUEUE_SIZE = 2
      TIMEOUT = 0.05
      TIMEOUT_TOLERANCE = 0.04
      IDLE_EVERY = 0.02
      IDLE_WAIT = 0.1
      HANG_LIMIT = 5

      def test_messages_come_out_in_the_order_they_were_pushed
        subscription = build_subscription(queue_size: 3)
        messages = %w[a b c].map { |name| message(name) }
        messages.each { |item| subscription.push(item) }
        received = []

        subscription.each do |item|
          received << item
          subscription.close if received.size == messages.size
        end

        assert_equal messages, received
      end

      def test_overflow_closes_the_subscription_without_blocking_the_publisher
        subscription = build_subscription(queue_size: QUEUE_SIZE)
        subscription.push(message("a"))
        subscription.push(message("b"))

        assert_equal false, subscription.push(message("c"))
        assert_predicate subscription, :closed?
        assert_equal :overflow, subscription.close_reason
      end

      def test_pop_with_timeout_returns_nil_and_keeps_the_subscription_open
        subscription = build_subscription
        started = monotonic_now

        assert_nil subscription.pop(timeout: TIMEOUT)

        elapsed = monotonic_now - started
        assert_operator elapsed, :>=, TIMEOUT - TIMEOUT_TOLERANCE
        refute_predicate subscription, :closed?
      end

      def test_close_wakes_a_fiber_waiting_on_pop_with_nil
        subscription = build_subscription
        result = :pending

        Sync do |task|
          waiter = task.async { result = subscription.pop }
          task.async { subscription.close }
          waiter.wait
        end

        assert_nil result
      end

      def test_each_calls_idle_while_waiting_and_ends_when_closed
        subscription = build_subscription
        idle_calls = 0
        received = []
        delivered = message("late")

        Sync do |task|
          consumer = task.async do
            subscription.each(idle: -> { idle_calls += 1 }, idle_every: IDLE_EVERY) { |item| received << item }
          end
          task.async do
            sleep IDLE_WAIT
            subscription.push(delivered)
            sleep IDLE_WAIT
            subscription.close
          end
          task.with_timeout(HANG_LIMIT) { consumer.wait }
        end

        assert_operator idle_calls, :>=, 1
        assert_equal [delivered], received
        assert_predicate subscription, :closed?
      end

      def test_each_without_block_raises_argument_error
        assert_raises(ArgumentError) { build_subscription.each }
      end

      def test_close_is_idempotent_and_keeps_the_first_reason
        calls = []
        subscription = build_subscription(on_close: ->(closed) { calls << closed })

        assert_same subscription, subscription.close(:shutdown)
        subscription.close(:overflow)

        assert_equal [subscription], calls
        assert_equal :shutdown, subscription.close_reason
      end

      def test_default_close_reason_is_closed
        subscription = build_subscription
        subscription.close

        assert_equal :closed, subscription.close_reason
      end

      def test_push_and_pop_after_close
        subscription = build_subscription
        subscription.push(message("a"))
        subscription.close

        assert_equal false, subscription.push(message("b"))
        assert_nil subscription.pop
      end

      def test_closing_discards_messages_already_queued
        subscription = build_subscription
        subscription.push(message("a"))
        subscription.close(:unavailable)

        assert_nil subscription.pop(timeout: 0)
      end

      def test_channels_are_frozen_copies
        names = +"orders"
        subscription = Subscription.new(channels: [names], queue_size: QUEUE_SIZE)

        assert_equal ["orders"], subscription.channels
        assert_predicate subscription.channels, :frozen?
        assert_predicate subscription.channels.first, :frozen?
      end

      def test_queue_size_must_be_a_positive_integer
        [0, -1, 1.5, "2", nil].each do |size|
          assert_raises(ArgumentError) { Subscription.new(channels: %w[orders], queue_size: size) }
        end
      end

      private

      def build_subscription(queue_size: QUEUE_SIZE, on_close: nil)
        Subscription.new(channels: %w[orders], queue_size: queue_size, on_close: on_close)
      end

      def build_message(name)
        Message.new(channel: "orders", event: :created, data: { "name" => name }, id: nil)
      end

      def monotonic_now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
