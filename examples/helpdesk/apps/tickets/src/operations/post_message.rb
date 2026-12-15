# frozen_string_literal: true

# A reply on a ticket. A closed ticket takes no more messages, so the history stays as it was closed. The message is
# published to the ticket's channel after the commit.
class Tickets::PostMessage < Boto::Operation
  repositories :ticket_repository, :message_repository
  include Tickets::Announce

  def call
    input => { ticket_id:, author_id:, text: }
    ticket = ticket_repository.find(ticket_id)
    return failure(:not_found, "ticket #{ticket_id} does not exist") unless ticket
    return failure(:closed, "ticket #{ticket_id} is closed") if ticket.status == Tickets::Ticket::CLOSED

    message, version = ticket_repository.transaction do
      [message_repository.create(ticket_id:, author_id:, text:),
       Tickets::ChannelVersionRepository.next_version(Tickets::Channel.ticket(ticket_id))]
    end
    announce_message(message, version)
    message
  end
end
