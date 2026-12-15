# frozen_string_literal: true

# Publishes the events of a change. Call it after the transaction of the change has committed: publish refuses to run
# inside a transaction, and a subscriber must never see a change that could still roll back.
module Tickets::Announce
  def announce_ticket(ticket, ticket_version:, queue_version:)
    data = Tickets::TicketSchema.serialize(ticket)
    publish(Tickets::Channel.ticket(ticket.id), :ticket, data, id: ticket_version)
    publish(Tickets::Channel.queue, :ticket, data, id: queue_version)
  end

  def announce_queued(ticket, version)
    publish(Tickets::Channel.queue, :ticket, Tickets::TicketSchema.serialize(ticket), id: version)
  end

  def announce_message(message, version)
    publish(Tickets::Channel.ticket(message.ticket_id), :message, Tickets::MessageSchema.serialize(message),
            id: version)
  end
end
