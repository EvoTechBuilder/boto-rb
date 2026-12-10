# frozen_string_literal: true

class Tickets::Messages::Create < Boto::Endpoint
  post "/tickets/:id/messages"
  param :id, Integer
  authorize { |principal, id:| Tickets::Access::Ticket.visible?(Tickets::TicketRepository.find(id), principal) }
  body Tickets::MessageInputSchema
  returns Tickets::MessageSchema

  def call(id:, body:)
    result = Tickets::PostMessage.call({ ticket_id: id, author_id: principal[:sub], text: body.text })
    return result.value if result.success?

    Tickets::Errors::OperationFailure.raise_for(result.failure)
  end
end
