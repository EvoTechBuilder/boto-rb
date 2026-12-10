# frozen_string_literal: true

class Tickets::ChangeStatus < Boto::Operation
  def call
    input => {ticket_id:, status:}
    return failure(:not_found, "ticket #{ticket_id} does not exist") unless Tickets::TicketRepository.find(ticket_id)

    Tickets::TicketRepository.update(ticket_id, status:)
  end
end
