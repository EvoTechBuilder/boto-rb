# frozen_string_literal: true

# Who is typing in a ticket, over a WebSocket: each message sets the sender's flag, and leaving the socket clears it.
# The flags travel on the ticket's typing channel, so every process relays them to the tabs of the ticket.
class Tickets::Tickets::Typing < Boto::Endpoint
  get "/tickets/:id/typing"
  param :id, Integer
  authorize { |principal, id:| Tickets::Access::Ticket.visible?(Tickets::TicketRepository.find(id), principal) }
  socket receives: { typing: Tickets::TypingInputSchema }, sends: { typing: Tickets::TypingSchema }

  def call(id:)
    updates = subscribe(Tickets::Channel.typing(id))

    connect(updates) do |socket|
      socket.relay updates
      socket.each { |message| announce(id, message.data.active) }
      announce(id, false)
    end
  end

  private

  def announce(id, active)
    publish(Tickets::Channel.typing(id), :typing, { user_id: principal[:sub], active: })
  end
end
