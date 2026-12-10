# frozen_string_literal: true

# An agent takes a ticket: it becomes theirs and, while it is open, moves to in progress.
class Tickets::AssignTicket < Boto::Operation
  def call
    input => {ticket_id:, agent_id:}
    ticket = Tickets::TicketRepository.find(ticket_id)
    return failure(:not_found, "ticket #{ticket_id} does not exist") unless ticket

    status = ticket.status == Tickets::Ticket::OPEN ? Tickets::Ticket::IN_PROGRESS : ticket.status
    Tickets::TicketRepository.update(ticket_id, agent_id:, status:)
  end
end
