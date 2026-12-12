# frozen_string_literal: true

# The agents' queue, live: only agents may subscribe. The same subscribe-before-snapshot order as the ticket stream.
class Tickets::Queue::Events < Boto::Endpoint
  repository :ticket_repository
  get "/queue/events"
  authorize { |principal| Tickets::Access::Role.agent?(principal) }
  events state: Tickets::QueueStateSchema, ticket: Tickets::TicketSchema

  def call
    updates = subscribe(Tickets::Channel.queue)
    version, snapshot = read_state

    stream(updates) do |events|
      events.emit :state, snapshot, id: version unless events.last_id == version
      events.forward updates, after: version
    end
  end

  private

  def read_state
    ticket_repository.transaction(isolation: :repeatable_read) do
      [Tickets::ChannelVersionRepository.current(Tickets::Channel.queue), Tickets::QueueSnapshot.call]
    end
  end
end
