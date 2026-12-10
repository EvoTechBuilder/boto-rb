# frozen_string_literal: true

require "test_helper"

class Tickets::Queue::IndexTest < Minitest::Test
  def test_an_agent_sees_the_open_tickets_only
    agent = new_user(role: "agent")
    open_ticket = new_ticket
    new_ticket(status: "closed")

    ids = json(http(:get, "/queue", token: token_for(agent))).map { _1["id"] }

    assert_equal [open_ticket.id], ids
  end

  def test_a_customer_is_403
    assert_equal 403, http(:get, "/queue", token: token_for(new_user)).status
  end
end
