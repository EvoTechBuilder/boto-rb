# frozen_string_literal: true

class Tickets::Tickets::Create < Boto::Endpoint
  post "/tickets"
  authorize { |principal| Tickets::Access::Role.customer?(principal) }
  body Tickets::TicketInputSchema
  returns Tickets::TicketSchema

  def call(body:)
    result = Tickets::OpenTicket.call(body.to_h.merge(customer_id: principal[:sub], now: Time.now))
    return result.value if result.success?

    Tickets::Errors::OperationFailure.raise_for(result.failure)
  end
end
