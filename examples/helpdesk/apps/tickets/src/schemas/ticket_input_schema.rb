# frozen_string_literal: true

class Tickets::TicketInputSchema < Boto::Schema
  field :subject, String, min: 1, max: 200
  field :priority, String, enum: Tickets::Ticket::PRIORITIES
  # The first message of the ticket, written by the customer.
  field :text, String, min: 1, max: 4000
end
