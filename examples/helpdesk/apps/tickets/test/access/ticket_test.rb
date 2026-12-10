# frozen_string_literal: true

require "test_helper"

class Tickets::Access::TicketTest < Minitest::Test
  def ticket_of(customer_id) = Struct.new(:customer_id).new(customer_id)

  def test_a_customer_sees_only_its_own_tickets
    customer = { sub: 1, role: "customer" }

    assert Tickets::Access::Ticket.visible?(ticket_of(1), customer)
    refute Tickets::Access::Ticket.visible?(ticket_of(2), customer)
  end

  def test_an_agent_sees_every_ticket
    agent = { sub: 9, role: "agent" }

    assert Tickets::Access::Ticket.visible?(ticket_of(1), agent)
  end

  def test_a_missing_ticket_is_not_visible_to_anyone
    refute Tickets::Access::Ticket.visible?(nil, { sub: 9, role: "agent" })
  end
end
