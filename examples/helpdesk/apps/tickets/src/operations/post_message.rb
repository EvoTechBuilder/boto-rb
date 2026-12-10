# frozen_string_literal: true

# A reply on a ticket. A closed ticket takes no more messages, so the history stays as it was closed. The message is
# published to the ticket's channel after the commit.
class Tickets::PostMessage < Boto::Operation
  include Tickets::Announce

  def call
    input => {ticket_id:, author_id:, text:}
    ticket = Tickets::TicketRepository.find(ticket_id)
    return failure(:not_found, "ticket #{ticket_id} does not exist") unless ticket
    return failure(:closed, "ticket #{ticket_id} is closed") if ticket.status == Tickets::Ticket::CLOSED

    message, version = Tickets::TicketRepository.transaction do
      [Tickets::MessageRepository.create(ticket_id:, author_id:, text:),
       Tickets::ChannelVersionRepository.next_version(Tickets::Channel.ticket(ticket_id))]
    end
    announce_message(message, version)
    message
  end
end
