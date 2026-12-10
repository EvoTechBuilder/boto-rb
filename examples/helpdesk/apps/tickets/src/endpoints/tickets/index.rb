# frozen_string_literal: true

# A customer lists its own tickets; an agent lists every ticket.
class Tickets::Tickets::Index < Boto::Endpoint
  get "/tickets"
  returns [Tickets::TicketSchema]

  def call
    return Tickets::TicketRepository.all(order: :opened_at) if Tickets::Access::Role.agent?(principal)

    Tickets::TicketRepository.where(customer_id: principal[:sub], order: :opened_at)
  end
end
