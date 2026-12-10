# frozen_string_literal: true

# Changes a ticket and bumps the versions of its channel and of the queue, in one transaction: the versions the events
# carry commit together with the change they describe.
module Tickets::TicketWrite
  def self.update(ticket_id, **attrs)
    Tickets::TicketRepository.transaction do
      ticket = Tickets::TicketRepository.update(ticket_id, **attrs)
      [ticket,
       Tickets::ChannelVersionRepository.next_version(Tickets::Channel.ticket(ticket_id)),
       Tickets::ChannelVersionRepository.next_version(Tickets::Channel.queue)]
    end
  end
end
