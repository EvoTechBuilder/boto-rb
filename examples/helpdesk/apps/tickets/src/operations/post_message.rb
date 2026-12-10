# frozen_string_literal: true

# A reply on a ticket. A closed ticket takes no more messages, so the history stays as it was closed.
class Tickets::PostMessage < Boto::Operation
  def call
    input => {ticket_id:, author_id:, text:}
    ticket = Tickets::TicketRepository.find(ticket_id)
    return failure(:not_found, "ticket #{ticket_id} does not exist") unless ticket
    return failure(:closed, "ticket #{ticket_id} is closed") if ticket.status == Tickets::Ticket::CLOSED

    Tickets::MessageRepository.create(ticket_id:, author_id:, text:)
  end
end
