# frozen_string_literal: true

class Tickets::Attachments::Create < Boto::Endpoint
  post "/tickets/:id/attachments"
  param :id, Integer
  authorize { |principal, id:| Tickets::Access::Ticket.visible?(Tickets::TicketRepository.find(id), principal) }
  body Tickets::AttachmentInputSchema
  returns Tickets::AttachmentSchema

  def call(id:, body:)
    result = Tickets::AttachFile.call({ ticket_id: id, author_id: principal[:sub], file: body.file })
    return result.value if result.success?

    Tickets::Errors::OperationFailure.raise_for(result.failure)
  end
end
