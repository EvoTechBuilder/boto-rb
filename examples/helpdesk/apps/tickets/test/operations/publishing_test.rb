# frozen_string_literal: true

require "test_helper"

# Each change publishes its event after the commit, with the version of its channel. A failed change publishes nothing.
class Tickets::PublishingTest < Minitest::Test
  def teardown
    (@listened || []).each(&:close)
  end

  def listen(channel)
    (@listened ||= []) << super
    @listened.last
  end

  def test_opening_a_ticket_publishes_it_to_the_queue
    queue = listen(Tickets::Channel.queue)
    customer = new_user

    ticket = Tickets::OpenTicket.call({ customer_id: customer.id, subject: "Sem internet", priority: "high",
                                        text: "Caiu", now: Time.now }).value
    event = next_event(queue)

    assert_equal "ticket", event.event.to_s
    assert_equal 1, event.id
    assert_equal ticket.id, event.data["id"]
    assert_equal "open", event.data["status"]
  end

  def test_a_reply_is_published_to_the_ticket_channel
    customer = new_user
    ticket = new_ticket(customer:)
    channel = listen(Tickets::Channel.ticket(ticket.id))

    Tickets::PostMessage.call({ ticket_id: ticket.id, author_id: customer.id, text: "Oi" })
    event = next_event(channel)

    assert_equal "message", event.event.to_s
    assert_equal 1, event.id
    assert_equal "Oi", event.data["text"]
  end

  def test_a_status_change_is_published_to_the_ticket_and_the_queue
    ticket = new_ticket
    ticket_channel = listen(Tickets::Channel.ticket(ticket.id))
    queue = listen(Tickets::Channel.queue)

    Tickets::ChangeStatus.call({ ticket_id: ticket.id, status: "closed" })

    [ticket_channel, queue].each do |subscription|
      event = next_event(subscription)
      assert_equal "ticket", event.event.to_s
      assert_equal 1, event.id
      assert_equal "closed", event.data["status"]
    end
  end

  def test_taking_a_ticket_is_published_with_the_agent_and_the_new_status
    agent = new_user(role: "agent")
    ticket = new_ticket
    ticket_channel = listen(Tickets::Channel.ticket(ticket.id))

    Tickets::AssignTicket.call({ ticket_id: ticket.id, agent_id: agent.id })
    event = next_event(ticket_channel)

    assert_equal agent.id, event.data["agent_id"]
    assert_equal "in_progress", event.data["status"]
  end

  def test_a_refused_change_publishes_nothing
    customer = new_user
    closed = new_ticket(customer:, status: "closed")
    channel = listen(Tickets::Channel.ticket(closed.id))

    result = Tickets::PostMessage.call({ ticket_id: closed.id, author_id: customer.id, text: "Ainda?" })

    assert_equal :closed, result.failure.code
    assert_nil next_event(channel)
  end
end
