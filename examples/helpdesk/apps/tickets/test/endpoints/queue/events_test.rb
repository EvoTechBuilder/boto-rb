# frozen_string_literal: true

require "test_helper"

class Tickets::Queue::EventsTest < Minitest::Test
  def test_only_the_agents_may_subscribe_to_the_queue
    authorization = Tickets::Queue::Events.authorization

    assert authorization.call(principal_of(new_user(role: "agent")))
    refute authorization.call(principal_of(new_user))
  end

  def test_a_customer_is_403_on_the_queue_stream
    assert_equal 403, http(:get, "/queue/events", token: token_for(new_user)).status
  end

  def test_the_snapshot_of_the_queue_carries_the_version_of_the_queue_channel
    Tickets::ChannelVersionRepository.next_version(Tickets::Channel.queue)
    ticket = new_ticket

    state = Tickets::QueueSnapshot.call

    assert_equal [ticket.id], state[:items].map { _1[:id] }
    assert_equal 1, Tickets::ChannelVersionRepository.current(Tickets::Channel.queue)
  end
end
