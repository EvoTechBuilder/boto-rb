# frozen_string_literal: true

require "test_helper"
require "async"

module Boto
  module PubSub
    class MemoryStoreTest < Minitest::Test
      QUEUE_SIZE = 10

      def setup
        @store = MemoryStore.new.start
      end

      def payload(data = 1) = PubSub.encode(:status, data, nil)

      def test_every_subscriber_of_a_channel_receives_the_message
        first = @store.subscribe(["orders"], queue_size: QUEUE_SIZE)
        second = @store.subscribe(["orders"], queue_size: QUEUE_SIZE)

        assert_equal 2, @store.publish("orders", payload(5))
        assert_equal 5, first.pop(timeout: 0).data
        assert_equal 5, second.pop(timeout: 0).data
      end

      def test_one_subscription_on_two_channels_gets_each_with_its_channel
        subscription = @store.subscribe(%w[orders users], queue_size: QUEUE_SIZE)

        @store.publish("orders", payload(1))
        @store.publish("users", payload(2))

        first = subscription.pop(timeout: 0)
        second = subscription.pop(timeout: 0)
        assert_equal ["orders", 1], [first.channel, first.data]
        assert_equal ["users", 2], [second.channel, second.data]
      end

      def test_duplicate_channels_do_not_double_the_delivery
        subscription = @store.subscribe(%w[orders orders], queue_size: QUEUE_SIZE)

        assert_equal 1, @store.publish("orders", payload)
        assert subscription.pop(timeout: 0)
        assert_nil subscription.pop(timeout: 0)
      end

      def test_publish_without_subscribers_returns_zero
        assert_equal 0, @store.publish("nobody", payload)
      end

      def test_close_removes_the_subscription_and_the_empty_channel
        subscription = @store.subscribe(["orders"], queue_size: QUEUE_SIZE)

        subscription.close

        assert_equal 0, @store.publish("orders", payload)
        assert_equal 0, @store.channel_count
      end

      def test_closing_one_of_two_keeps_the_channel_for_the_other
        closed = @store.subscribe(["orders"], queue_size: QUEUE_SIZE)
        open = @store.subscribe(["orders"], queue_size: QUEUE_SIZE)

        closed.close

        assert_equal 1, @store.publish("orders", payload)
        assert_equal 1, @store.channel_count
        assert_equal 1, open.pop(timeout: 0).data
      end

      def test_drain_refuses_new_subscriptions
        @store.drain

        assert_raises(PubSub::Unavailable) { @store.subscribe(["orders"], queue_size: QUEUE_SIZE) }
        refute_predicate @store, :available?
      end

      def test_stop_closes_open_subscriptions_with_shutdown
        first = @store.subscribe(["orders"], queue_size: QUEUE_SIZE)
        second = @store.subscribe(%w[orders users], queue_size: QUEUE_SIZE)

        @store.stop

        assert_equal :shutdown, first.close_reason
        assert_equal :shutdown, second.close_reason
        assert_equal 0, @store.channel_count
        refute_predicate @store, :available?
      end

      def test_subscribe_without_channels_raises_argument_error
        assert_raises(ArgumentError) { @store.subscribe([], queue_size: QUEUE_SIZE) }
      end

      def test_a_slow_subscriber_is_closed_with_overflow_and_the_others_keep_receiving
        slow = @store.subscribe(["orders"], queue_size: 1)
        fast = @store.subscribe(["orders"], queue_size: QUEUE_SIZE)

        assert_equal 2, @store.publish("orders", payload(1))
        assert_equal 1, @store.publish("orders", payload(2))

        assert_equal :overflow, slow.close_reason
        assert_nil slow.pop(timeout: 0)
        assert_equal [1, 2], [fast.pop(timeout: 0).data, fast.pop(timeout: 0).data]
        assert_equal 1, @store.channel_count
      end

      def test_fiber_parked_on_pop_receives_a_message_published_by_another_fiber
        received = Sync do
          subscription = @store.subscribe(["orders"], queue_size: QUEUE_SIZE)
          waiting = Async { subscription.pop(timeout: 1) }
          sleep 0
          @store.publish("orders", payload(9))
          waiting.wait
        end

        assert_equal 9, received.data
      end
    end
  end
end
