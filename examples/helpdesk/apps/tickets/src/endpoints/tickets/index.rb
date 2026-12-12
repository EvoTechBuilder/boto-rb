# frozen_string_literal: true

# A customer lists its own tickets; an agent lists every ticket.
class Tickets::Tickets::Index < Boto::Endpoint
  repository :ticket_repository
  get "/tickets"
  returns [Tickets::TicketSchema]

  def call
    return ticket_repository.all(order: :opened_at) if Tickets::Access::Role.agent?(principal)

    ticket_repository.where(customer_id: principal[:sub], order: :opened_at)
  end
end
