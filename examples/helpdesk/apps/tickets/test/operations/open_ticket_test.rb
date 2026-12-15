# frozen_string_literal: true

require "test_helper"

class Tickets::OpenTicketTest < Minitest::Test
  NOW = Time.utc(2026, 12, 9, 10, 0, 0)

  def open_ticket(customer, priority: "high")
    Tickets::OpenTicket.call({ customer_id: customer.id, subject: "Sem internet", priority:, text: "Caiu agora",
                               now: NOW })
  end

  def test_opens_the_ticket_with_its_sla_deadline
    ticket = open_ticket(new_user).value

    assert_equal "open", ticket.status
    assert_equal NOW + (4 * 3600), ticket.due_at
  end

  def test_the_first_message_is_written_with_the_ticket
    customer = new_user
    ticket = open_ticket(customer).value

    messages = Tickets::MessageRepository.where(ticket_id: ticket.id)

    assert_equal ["Caiu agora"], messages.map(&:text)
    assert_equal customer.id, messages.first.author_id
  end

  def test_an_invalid_priority_opens_nothing
    customer = new_user

    result = open_ticket(customer, priority: "urgent")

    assert_equal :unknown_priority, result.failure.code
    assert_equal 0, Tickets::TicketRepository.count(customer_id: customer.id)
  end
end
