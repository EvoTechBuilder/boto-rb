# frozen_string_literal: true

# Changes the status of a ticket; the change is published to the ticket's channel and to the queue, after the commit.
class Tickets::ChangeStatus < Boto::Operation
  repository :ticket_repository
  include Tickets::Announce

  def call
    input => { ticket_id:, status: }
    return failure(:not_found, "ticket #{ticket_id} does not exist") unless ticket_repository.find(ticket_id)

    ticket, ticket_version, queue_version = Tickets::TicketWrite.update(ticket_id, status:)
    announce_ticket(ticket, ticket_version:, queue_version:)
    ticket
  end
end
