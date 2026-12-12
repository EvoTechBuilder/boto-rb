# frozen_string_literal: true

class Tickets::Tickets::Show < Boto::Endpoint
  repository :ticket_repository
  get "/tickets/:id"
  param :id, Integer
  authorize { |principal, id:| Tickets::Access::Ticket.visible?(Tickets::TicketRepository.find(id), principal) }
  returns Tickets::TicketSchema

  def call(id:)
    ticket_repository.find(id) or not_found
  end
end
