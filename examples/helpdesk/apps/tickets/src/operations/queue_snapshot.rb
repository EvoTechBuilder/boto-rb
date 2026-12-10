# frozen_string_literal: true

# The open tickets, the ones due first: what the queue stream sends first.
module Tickets::QueueSnapshot
  def self.call
    items = Tickets::TicketRepository.where(status: Tickets::Ticket::OPEN, order: :due_at)
    { items: items.map { Tickets::TicketSchema.serialize(_1) } }
  end
end
