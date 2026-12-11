# frozen_string_literal: true

# The open tickets, the ones due first: what the queue stream sends first.
# The values stay raw here: the state schema serializes them, and a value serialized twice would not coerce back.
module Tickets::QueueSnapshot
  def self.call
    items = Tickets::TicketRepository.where(status: Tickets::Ticket::OPEN, order: :due_at)
    { items: items.map(&:to_h) }
  end
end
