# frozen_string_literal: true

require "test_helper"

# Each change publishes its status after the commit. A refused change publishes nothing.
class KitchenOrdersPublishingTest < Minitest::Test
  def teardown
    (@listened || []).each(&:close)
  end

  def watch(channel)
    (@listened ||= []) << listen(channel)
    @listened.last
  end

  def test_placing_an_order_publishes_it_to_the_queue
    dish = new_dish
    queue = watch(Kitchen::Orders::Channel::QUEUE)

    order = place_order(dish)
    event = next_event(queue)

    assert_equal "order", event.event.to_s
    assert_equal({ "id" => order[:id], "status" => "received" }, event.data)
  end

  def test_advancing_an_order_publishes_it_to_the_queue_and_its_channel
    order = place_order(new_dish)
    queue = watch(Kitchen::Orders::Channel::QUEUE)
    channel = watch(Kitchen::Orders::Channel.order(order[:id]))

    Kitchen::Orders::AdvanceStatus.call(id: order[:id], from: "received", role: "cook")

    [queue, channel].each do |subscription|
      event = next_event(subscription)
      assert_equal({ "id" => order[:id], "status" => "preparing" }, event.data)
    end
  end

  def test_a_refused_advance_publishes_nothing
    order = place_order(new_dish)
    channel = watch(Kitchen::Orders::Channel.order(order[:id]))

    result = Kitchen::Orders::AdvanceStatus.call(id: order[:id], from: "ready", role: "cook")

    assert_equal [:conflict, nil], [result.failure.code, next_event(channel)]
  end
end
