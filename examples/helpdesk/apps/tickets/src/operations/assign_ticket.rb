# frozen_string_literal: true

# An agent takes a ticket: it becomes theirs and, while it is open, moves to in progress. The change is published to the
# ticket's channel and to the queue, after the commit.
class Tickets::AssignTicket < Boto::Operation
  repository :ticket_repository
  include Tickets::Announce

  def call
    input => { ticket_id:, agent_id: }
    ticket = ticket_repository.find(ticket_id)
    return failure(:not_found, "ticket #{ticket_id} does not exist") unless ticket

    status = ticket.status == Tickets::Ticket::OPEN ? Tickets::Ticket::IN_PROGRESS : ticket.status
    assigned, ticket_version, queue_version = Tickets::TicketWrite.update(ticket_id, agent_id:, status:)
    announce_ticket(assigned, ticket_version:, queue_version:)
    assigned
  end
end
