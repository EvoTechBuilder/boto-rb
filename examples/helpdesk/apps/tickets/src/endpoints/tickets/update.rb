# frozen_string_literal: true

class Tickets::Tickets::Update < Boto::Endpoint
  patch "/tickets/:id"
  param :id, Integer
  authorize { |principal| Tickets::Access::Role.agent?(principal) }
  body Tickets::StatusInputSchema
  returns Tickets::TicketSchema

  def call(id:, body:)
    result = Tickets::ChangeStatus.call({ ticket_id: id, status: body.status })
    return result.value if result.success?

    Tickets::Errors::OperationFailure.raise_for(result.failure)
  end
end
