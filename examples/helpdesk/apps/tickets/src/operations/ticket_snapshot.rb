# frozen_string_literal: true

# The state a ticket stream sends first: the ticket and its messages in order.
# The events after it come from the channel.
# The values stay raw here: the state schema serializes them, and a value serialized twice would not coerce back.
module Tickets::TicketSnapshot
  def self.call(ticket_id)
    messages = Tickets::MessageRepository.where(ticket_id:, order: :id)
    { ticket: Tickets::TicketRepository.find!(ticket_id).to_h, messages: messages.map(&:to_h) }
  end
end
