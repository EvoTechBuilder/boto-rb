# frozen_string_literal: true

# Opens a ticket with its first message in one transaction, so a ticket never exists without its message.
class Tickets::OpenTicket < Boto::Operation
  def call
    input => {customer_id:, subject:, priority:, text:, now:}
    deadline = Tickets::Sla::Deadline.call({ priority:, opened_at: now })
    return deadline if deadline.failure?

    Tickets::TicketRepository.transaction do
      ticket = Tickets::TicketRepository.create(subject:, status: Tickets::Ticket::OPEN, priority:, customer_id:,
                                                opened_at: now, due_at: deadline.value)
      Tickets::MessageRepository.create(ticket_id: ticket.id, author_id: customer_id, text:)
      ticket
    end
  end
end
