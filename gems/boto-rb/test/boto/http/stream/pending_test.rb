# frozen_string_literal: true

require "test_helper"

class Boto::StreamPendingTest < Minitest::Test
  KEY = Boto::PubSub::Helpers::SUBSCRIPTIONS_KEY

  def subscription(channel) = Boto::PubSub::Subscription.new(channels: [channel], queue_size: 10)

  def pending(subscriptions) = Boto::Stream::Pending.new(subscriptions:, block: ->(_writer) {})

  def test_live_subscriptions_is_the_request_list_and_holds_the_adopted_ones
    adopted = subscription("orders")
    env = {}

    live = pending([adopted]).live_subscriptions(env)

    assert_same live, env[KEY]
    assert_equal [adopted], live
  end

  def test_a_subscription_opened_later_in_the_same_list_is_seen_too
    env = {}
    stream = pending([])
    live = stream.live_subscriptions(env)
    later = subscription("users")

    live << later

    assert_same later, stream.live_subscriptions(env).first
  end

  def test_adopted_subscriptions_already_in_the_list_are_not_added_twice
    adopted = subscription("orders")
    env = { KEY => [adopted] }

    assert_equal [adopted], pending([adopted]).live_subscriptions(env)
  end
end
