# frozen_string_literal: true

# The agents' queue: the open tickets, the ones due first.
class Tickets::Queue::Index < Boto::Endpoint
  repository :ticket_repository
  get "/queue"
  authorize { |principal| Tickets::Access::Role.agent?(principal) }
  returns [Tickets::TicketSchema]

  def call = ticket_repository.where(status: Tickets::Ticket::OPEN, order: :due_at)
end
