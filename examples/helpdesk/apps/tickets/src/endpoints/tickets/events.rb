# frozen_string_literal: true

# The conversation of a ticket, live. Subscribes before it reads the snapshot, so a change committed in between waits in
# the queue. A client that reconnects with the version it already has gets no snapshot: the events after it come alone.
class Tickets::Tickets::Events < Boto::Endpoint
  repository :ticket_repository
  get "/tickets/:id/events"
  param :id, Integer
  authorize { |principal, id:| Tickets::Access::Ticket.visible?(Tickets::TicketRepository.find(id), principal) }
  events state: Tickets::TicketStateSchema, ticket: Tickets::TicketSchema, message: Tickets::MessageSchema

  def call(id:)
    updates = subscribe(Tickets::Channel.ticket(id))
    version, snapshot = read_state(id)

    stream(updates) do |events|
      events.emit :state, snapshot, id: version unless events.last_id == version
      events.forward updates, after: version
    end
  end

  private

  # One read for the version and the state: a change committed in between is either in the snapshot
  # or after its version.
  def read_state(id)
    ticket_repository.transaction(isolation: :repeatable_read) do
      [Tickets::ChannelVersionRepository.current(Tickets::Channel.ticket(id)), Tickets::TicketSnapshot.call(id)]
    end
  end
end
