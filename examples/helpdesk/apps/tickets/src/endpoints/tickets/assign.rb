# frozen_string_literal: true

class Tickets::Tickets::Assign < Boto::Endpoint
  post "/tickets/:id/assign"
  param :id, Integer
  authorize { |principal| Tickets::Access::Role.agent?(principal) }
  returns Tickets::TicketSchema

  def call(id:)
    result = Tickets::AssignTicket.call({ ticket_id: id, agent_id: principal[:sub] })
    return result.value if result.success?

    Tickets::Errors::OperationFailure.raise_for(result.failure)
  end
end
